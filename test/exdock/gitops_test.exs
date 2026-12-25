defmodule Exdock.GitOpsTest do
  use ExdockWeb.LiveCase

  import Exdock.GitOpsRuntimeFake, only: [report: 3, settle: 1, spec: 1]

  alias Exdock.{GitOps, GitOpsRuntimeFake, Operations}
  alias Exdock.GitOps.{Engine, Managed, Source, Stack, Store}
  alias Exdock.Runtime.Command
  alias Exdock.Server.Jobs.Result
  alias Exdock.Server.State.Storage.Persistence.UserSettings

  @moduletag :capture_log

  setup do
    start_supervised!({Exdock.Database.Vault, name: Exdock.Database.Vault})
    GitOpsRuntimeFake.install(self())

    on_exit(fn ->
      :persistent_term.erase(Managed)
      :persistent_term.erase(GitOpsRuntimeFake)
    end)

    {:ok, source} = Store.save_source(%Source{}, %{"url" => "https://git.test/me/homelab", "branch" => "main"})
    stack = Exdock.Repo.insert!(stack(source))
    Store.refresh_managed()
    %{stack: stack}
  end

  test "starting a container the user stopped releases it and deploys the newest version", %{stack: stack} do
    engine = start_engine!()
    Store.hold("nas", "web", "app", "web-app-1")
    report(engine, "nas", [])

    assert {:ok, operation_id} = Operations.start_container("nas", "web-app-1")
    assert_receive {:command, ^operation_id, %Command.Stack{action: :deploy_stack} = command}
    assert spec(command)["held"] == []
    assert Store.holds(stack) == []
  end

  test "an ordinary container starts as before" do
    assert :unmanaged = GitOps.start("nas", "web-app-1")
    assert {:ok, _operation_id} = Operations.start_container("nas", "unrelated")
  end

  test "a paused stack does not turn a start into a deployment", %{stack: stack} do
    start_engine!()
    Store.update_stack(stack, paused: true)
    Store.hold("nas", "web", "app", "web-app-1")
    assert :unmanaged = GitOps.start("nas", "web-app-1")
    assert Store.holds(stack) == []
  end

  test "recognizes containers of deployed stacks only", %{stack: stack} do
    container = %{node: "nas", core: %{configuration: %{labels: labels("web")}}}
    assert Managed.container?(container)
    refute Managed.container?(%{container | node: "other"})
    refute Managed.container?(%{node: "nas", core: %{configuration: %{labels: nil}}})

    Store.update_stack(stack, deployed_tree: nil)
    Store.refresh_managed()
    refute Managed.container?(container)
    assert Managed.known?("nas", "web")
  end

  test "taking over keeps stopped services stopped but lets one-shot services run", %{stack: stack} do
    Store.update_stack(stack, deployed_tree: nil, adopted: false)
    engine = start_engine!()

    report(engine, "nas", [
      container("app", true, "always"),
      container("db", false, "always"),
      container("init", false, "no")
    ])

    assert {:ok, id} = GitOps.take_over(stack.id)
    assert_receive {:command, ^id, %Command.Stack{action: :deploy_stack} = command}
    assert spec(command)["held"] == ["db"]
  end

  test "a preview of a takeover expects what the takeover will do", %{stack: stack} do
    Store.update_stack(stack, deployed_tree: nil, adopted: false)
    :ok = Store.hold("nas", "web", "cache", "web-cache-1")
    engine = start_engine!()

    report(engine, "nas", [
      container("app", true, "always"),
      container("cache", false, "always"),
      container("db", false, "always"),
      container("init", false, "no")
    ])

    assert {:ok, id} = GitOps.preview(stack.id)
    assert_receive {:command, ^id, %Command.Stack{action: :preview_stack} = preview}
    assert Enum.sort(spec(preview)["held"]) == ["cache", "db"]
    # Looking at a preview is not a decision yet.
    assert [%{service: "cache"}] = Store.holds(stack)

    :ok = Exdock.Events.operation_finished(id, :stack_preview, Result.new(id, "nas", %{"output" => ""}, nil))
    settle(engine)

    assert {:ok, id} = GitOps.take_over(stack.id)
    assert_receive {:command, ^id, %Command.Stack{action: :deploy_stack} = deploy}
    assert Enum.sort(spec(deploy)["held"]) == ["cache", "db"]
  end

  test "a preview of a managed stack still starts containers that stopped by themselves", %{stack: stack} do
    Store.update_stack(stack, paused: true)
    engine = start_engine!()
    report(engine, "nas", [container("app", false, "always")])

    assert {:ok, id} = GitOps.preview(stack.id)
    assert_receive {:command, ^id, %Command.Stack{action: :preview_stack} = preview}
    assert spec(preview)["held"] == []
  end

  test "a refused takeover does not mark containers as stopped by the user", %{stack: stack} do
    Store.update_stack(stack, deployed_tree: nil, adopted: false)
    :ok = Store.hold("nas", "web", "cache", "web-cache-1")
    engine = start_engine!()
    report(engine, "nas", [container("app", true, "always"), container("db", false, "always")])

    {:ok, _row} = UserSettings.insert(%{Exdock.Domain.UserSettings.default() | gitops_enabled: false})
    Exdock.Events.publish(:settings, %{source: :settings, data: %{}})
    settle(engine)

    assert {:error, :disabled} = GitOps.take_over(stack.id)
    assert [%{service: "cache"}] = Store.holds(stack)
  end

  test "disconnecting a repository forgets its stacks without touching the node", %{stack: stack} do
    engine = start_engine!()
    report(engine, "nas", [container("app", true, "always")])
    assert :ok = Operations.disconnect_repository(stack.source_id)
    settle(engine)
    refute_received {:command, _id, %Command.Stack{}}
    refute Managed.known?("nas", "web")
  end

  test "releasing is limited to stacks that left Git", %{stack: stack} do
    assert {:error, :in_git} = GitOps.release(stack.id)
    Store.update_stack(stack, gone: true)
    assert :ok = GitOps.release(stack.id)
    assert Store.stack(stack.id) == nil
  end

  test "file contents never appear in an inspected command" do
    command = Command.Stack.deploy("nas", %{"project" => "web", "files" => [%{"content" => "hunter22"}]})
    refute inspect(command) =~ "hunter22"
  end

  defp start_engine! do
    tasks = start_supervised!(Task.Supervisor)

    start_supervised!(
      {Engine, name: Engine, runtime: GitOpsRuntimeFake, tasks: tasks, interval: to_timeout(hour: 1), confirm_after: 0}
    )
  end

  defp stack(source) do
    %Stack{
      source_id: source.id,
      node: "nas",
      project: "web",
      path: "nas/web",
      tree: "t1",
      commit: "c1",
      deployed_tree: "t1",
      adopted: true,
      files: [Exdock.Protocol.StackSpec.file("compose.yaml", "services: {}")]
    }
  end

  defp container(service, running?, restart) do
    %{
      id: service,
      name: "web-#{service}-1",
      project: "web",
      service: service,
      running?: running?,
      exit_code: 0,
      restart: restart
    }
  end

  defp labels(project), do: %{"com.docker.compose.project" => project, "com.docker.compose.service" => "app"}
end
