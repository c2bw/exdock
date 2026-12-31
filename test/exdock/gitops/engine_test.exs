defmodule Exdock.GitOps.EngineTest do
  use Exdock.DataCase

  import Exdock.GitOpsRuntimeFake, only: [report: 3, succeed: 4, fail: 4, settle: 1, spec: 1]

  alias Exdock.{GitOpsRuntimeFake, GitRepo}
  alias Exdock.GitOps.{Engine, Managed, Source, Store}
  alias Exdock.Runtime.Command
  alias Exdock.Server.State.Storage.Persistence.UserSettings

  @moduletag :tmp_dir
  @moduletag :capture_log

  setup %{tmp_dir: tmp} do
    Application.put_env(:exdock, :gitops_cache_dir, Path.join(tmp, "cache"))
    start_supervised!({Exdock.Database.Vault, name: Exdock.Database.Vault})
    GitOpsRuntimeFake.install(self())

    on_exit(fn ->
      Application.delete_env(:exdock, :gitops_cache_dir)
      :persistent_term.erase(Exdock.GitOps.Managed)
      :persistent_term.erase(GitOpsRuntimeFake)
    end)

    repo = GitRepo.create!(Path.join(tmp, "repo"))
    GitRepo.commit!(repo, %{"nas/web/compose.yaml" => "v1"})
    {:ok, source} = Store.save_source(%Source{}, %{"url" => "file://" <> repo, "branch" => "main"})
    :ok = Exdock.GitOps.subscribe()
    clock = start_supervised!({Agent, fn -> ~U[2030-01-01 00:00:00Z] end})
    tasks = start_supervised!(Task.Supervisor)

    engine =
      start_supervised!(
        {Engine,
         runtime: GitOpsRuntimeFake,
         tasks: tasks,
         interval: to_timeout(hour: 1),
         confirm_after: 0,
         now: fn -> Agent.get(clock, & &1) end}
      )

    wait_for_check()
    %{engine: engine, repo: repo, source: source, clock: clock}
  end

  describe "deploying" do
    test "waits for the node and then deploys what Git contains", %{engine: engine} do
      refute_deploy()
      assert %{status: :waiting_for_node} = stack(engine)

      report(engine, "nas", [])
      {id, command} = assert_deploy()
      assert %{"project" => "web", "files" => [%{"content" => "v1"}], "held" => []} = spec(command)
      assert %{status: :deploying} = stack(engine)

      succeed(engine, id, "nas", result(["app"]))
      assert %{status: :synced, deployed?: true, current?: true} = stack(engine)
      report(engine, "nas", [container("app")])
      refute_deploy()
    end

    test "a change reported by a live agent is enough to act on", %{engine: engine} do
      GitOpsRuntimeFake.put_containers("nas", [])
      :ok = Exdock.Events.publish(:node_changes, %{node: "nas"})
      settle(engine)
      assert_deploy()
    end

    test "a commit is deployed without a click", %{engine: engine, repo: repo} do
      deploy_first_version(engine)
      GitRepo.commit!(repo, %{"nas/web/compose.yaml" => "v2"})
      check(engine)
      {_id, command} = assert_deploy()
      assert [%{"content" => "v2"}] = spec(command)["files"]
    end

    test "only the stack that changed is deployed", %{engine: engine, repo: repo} do
      deploy_first_version(engine)
      GitRepo.commit!(repo, %{"nas/web/compose.yaml" => "v1", "nas/db/compose.yaml" => "x"})
      check(engine)
      {_id, command} = assert_deploy()
      assert command.project == "db"
      refute_deploy()
    end

    test "a failed deployment is retried a few times and then waits for a commit",
         %{engine: engine, repo: repo, clock: clock} do
      report(engine, "nas", [])

      for _attempt <- 1..3 do
        {id, _command} = assert_deploy()
        fail(engine, id, "nas", "port is already allocated")
        refute_deploy()
        advance(clock, 3600)
        report(engine, "nas", [])
      end

      refute_deploy()
      assert %{status: :failed, last_error: "port is already allocated"} = stack(engine)

      GitRepo.commit!(repo, %{"nas/web/compose.yaml" => "fixed"})
      check(engine)
      assert_deploy()
    end

    test "going back to the running version undoes what a failed deployment left behind",
         %{engine: engine, repo: repo, clock: clock} do
      deploy_first_version(engine)
      GitRepo.commit!(repo, %{"nas/web/compose.yaml" => "v2"})
      check(engine)
      {id, _command} = assert_deploy()
      left_behind = [container("app"), container("worker")]
      GitOpsRuntimeFake.put_containers("nas", left_behind)
      fail(engine, id, "nas", "manifest unknown")

      GitRepo.commit!(repo, %{"nas/web/compose.yaml" => "v1"})
      check(engine)
      {id, command} = assert_deploy()
      assert [%{"content" => "v1"}] = spec(command)["files"]

      # Until that worked, the stack is not in sync.
      fail(engine, id, "nas", "registry is down")
      assert %{status: :retrying, current?: false} = stack(engine)
      advance(clock, 3600)
      report(engine, "nas", left_behind)
      {id, _command} = assert_deploy()
      succeed(engine, id, "nas", result(["app"]))
      report(engine, "nas", [container("app")])
      assert %{status: :synced, current?: true} = stack(engine)
      refute_deploy()
    end

    test "going back after losing the node during a deployment deploys again", %{engine: engine, repo: repo} do
      deploy_first_version(engine)
      GitRepo.commit!(repo, %{"nas/web/compose.yaml" => "v2"})
      check(engine)
      {id, _command} = assert_deploy()
      send(engine, {:nodechange, :down, "nas"})
      fail(engine, id, "nas", :nodedown)

      GitRepo.commit!(repo, %{"nas/web/compose.yaml" => "v1"})
      check(engine)
      report(engine, "nas", [container("app")])
      {_id, command} = assert_deploy()
      assert [%{"content" => "v1"}] = spec(command)["files"]
    end

    test "a user can retry a failed stack at once", %{engine: engine} do
      report(engine, "nas", [])
      {id, _command} = assert_deploy()
      fail(engine, id, "nas", "no")
      assert %{status: :retrying} = stack(engine)
      stack_id = stack(engine).id
      assert {:ok, requested} = Engine.request(stack_id, :manual, [], engine)
      assert {^requested, _command} = assert_deploy()
    end

    test "losing the node neither counts as a failure nor as success", %{engine: engine} do
      report(engine, "nas", [])
      {id, _command} = assert_deploy()
      send(engine, {:nodechange, :down, "nas"})
      fail(engine, id, "nas", :nodedown)
      assert %{status: :waiting_for_node, last_error: nil} = stack(engine)
      report(engine, "nas", [])
      assert_deploy()
    end

    test "shows Compose output while it runs", %{engine: engine} do
      report(engine, "nas", [])
      {id, _command} = assert_deploy()
      message = Exdock.Server.Jobs.Message.new(id, :stack_deploy, "nas", "app Pulling\napp Pulled")
      send(engine, Exdock.Server.Jobs.Event.job_message(message))
      assert ["app Pulling", "app Pulled"] = stack(engine).progress
    end

    test "a server without a node report does nothing after a restart", %{engine: engine} do
      deploy_first_version(engine)
      send(engine, {:nodechange, :down, "nas"})
      send(engine, :tick)
      settle(engine)
      refute_deploy()
    end
  end

  describe "containers a user stopped" do
    test "stay stopped through new commits", %{engine: engine, repo: repo} do
      deploy_first_version(engine, ["app", "db"])
      Store.hold("nas", "web", "db", "web-db-1")
      report(engine, "nas", [container("app"), stopped("db")])
      report(engine, "nas", [container("app"), stopped("db")])
      refute_deploy()
      assert %{status: :synced, held: [%{service: "db"}]} = stack(engine)

      GitRepo.commit!(repo, %{"nas/web/compose.yaml" => "v2"})
      check(engine)
      {_id, command} = assert_deploy()
      assert spec(command)["held"] == ["db"]
    end

    test "are stopped again when Docker started them, for example after a reboot", %{engine: engine} do
      deploy_first_version(engine, ["app", "db"])
      Store.hold("nas", "web", "db", "web-db-1")
      report(engine, "nas", [container("app"), container("db")])
      refute_stop()
      report(engine, "nas", [container("app"), container("db")])
      assert_receive {:command, _id, %Command.Container{action: :stop_container, node: "nas", name: "web-db-1"}}
    end

    test "are not recreated by an image update", %{engine: engine} do
      deploy_first_version(engine, ["app", "db"])
      Store.hold("nas", "web", "db", "web-db-1")
      Engine.update_images([{"nas", "web", "db"}], engine)
      settle(engine)
      refute_deploy()
    end
  end

  describe "changes made outside Exdock" do
    test "are repaired once a second report confirms them", %{engine: engine} do
      deploy_first_version(engine)
      report(engine, "nas", [stopped("app")])
      refute_deploy()
      report(engine, "nas", [stopped("app")])
      assert_deploy()
    end

    test "a container that is only briefly stopped is left alone", %{engine: engine} do
      deploy_first_version(engine)
      report(engine, "nas", [stopped("app")])
      report(engine, "nas", [container("app")])
      report(engine, "nas", [stopped("app")])
      refute_deploy()
    end

    test "deleted and replaced containers are repaired too", %{engine: engine} do
      deploy_first_version(engine)
      report(engine, "nas", [])
      report(engine, "nas", [])
      {id, _command} = assert_deploy()
      succeed(engine, id, "nas", result(["app"]))
      foreign = %{container("app") | id: "someone-elses"}
      report(engine, "nas", [foreign])
      report(engine, "nas", [foreign])
      refute_deploy()
    end

    test "finished one-shot services are not started again", %{engine: engine} do
      report(engine, "nas", [])
      {id, _command} = assert_deploy()
      migrate = %{wire("migrate") | "state" => "exited", "restart" => "no"}
      succeed(engine, id, "nas", %{result(["app"]) | "containers" => [wire("app"), migrate]})
      finished = %{stopped("migrate") | exit_code: 0, restart: "no"}
      report(engine, "nas", [container("app"), finished])
      report(engine, "nas", [container("app"), finished])
      report(engine, "nas", [container("app")])
      report(engine, "nas", [container("app")])
      refute_deploy()
    end

    test "a container that keeps stopping is not restarted forever", %{engine: engine, clock: clock} do
      deploy_first_version(engine)

      for _repair <- 1..3 do
        report(engine, "nas", [stopped("app")])
        report(engine, "nas", [stopped("app")])
        {id, _command} = assert_deploy()
        succeed(engine, id, "nas", result(["app"]))
        advance(clock, 901)
        settle(engine)
        Store.update_stack(Store.stack_for("nas", "web"), deployed_at: Agent.get(clock, & &1))
      end

      report(engine, "nas", [stopped("app")])
      report(engine, "nas", [stopped("app")])
      refute_deploy()
      assert %{status: :failed, drift: ["app is stopped"]} = stack(engine)
    end
  end

  describe "user decisions" do
    test "a paused stack is left completely alone", %{engine: engine, repo: repo} do
      deploy_first_version(engine)
      Store.update_stack(Store.stack_for("nas", "web"), paused: true)
      GitRepo.commit!(repo, %{"nas/web/compose.yaml" => "v2"})
      check(engine)
      report(engine, "nas", [stopped("app")])
      report(engine, "nas", [stopped("app")])
      refute_deploy()
      assert %{status: :paused} = stack(engine)
    end

    test "containers Exdock did not create are not replaced without approval", %{engine: engine, repo: repo} do
      report(engine, "nas", [container("app")])
      refute_deploy()
      assert %{status: :takeover, id: id} = stack(engine)
      assert {:error, :needs_takeover} = Engine.request(id, :manual, [], engine)

      assert {:ok, preview} = Engine.preview(id, [], engine)
      assert_receive {:command, ^preview, %Command.Stack{action: :preview_stack}}
      succeed(engine, preview, "nas", %{"output" => "app Recreate"})
      assert %{status: :takeover, preview: {:ok, %{"output" => "app Recreate"}}} = stack(engine)
      refute_deploy()

      GitRepo.commit!(repo, %{"nas/web/compose.yaml" => "v2"})
      check(engine)
      assert %{status: :takeover, preview: nil} = stack(engine)

      assert {:ok, _id} = Engine.request(id, :takeover, [], engine)
      assert_deploy()
    end

    test "a failed first deployment does not count as approval", %{engine: engine, repo: repo} do
      Application.put_env(:exdock, :sops_command, "/missing/sops")
      on_exit(fn -> Application.delete_env(:exdock, :sops_command) end)
      env = "A=ENC[AES256_GCM,data:x]\nsops_mac=ENC[AES256_GCM,z]"
      GitRepo.commit!(repo, %{"nas/web/compose.yaml" => "v1", "nas/web/.env" => env})
      check(engine)
      report(engine, "nas", [])
      refute_deploy()
      assert %{last_error: "Cannot decrypt" <> _} = stack(engine)

      # Meanwhile the user starts the stack with another tool and corrects Git.
      report(engine, "nas", [container("app")])
      GitRepo.commit!(repo, %{"nas/web/compose.yaml" => "v1"})
      check(engine)
      refute_deploy()
      assert %{status: :takeover} = stack(engine)
    end

    test "a retry of a first deployment lets the agent check the containers", %{engine: engine} do
      report(engine, "nas", [])
      {id, _command} = assert_deploy()
      fail(engine, id, "nas", "registry is down")
      assert {:ok, _id} = Engine.request(stack(engine).id, :manual, [], engine)
      {_id, command} = assert_deploy()
      assert spec(command)["adopt"] == false
    end

    test "containers that appeared after the last report are not replaced either", %{engine: engine} do
      report(engine, "nas", [])
      {id, command} = assert_deploy()
      assert spec(command)["adopt"] == false
      data = %{"project" => "web", "containers" => [wire("app")]}

      :ok =
        Exdock.Events.operation_finished(
          id,
          :stack_deploy,
          Exdock.Server.Jobs.Result.new(id, "nas", data, Exdock.Protocol.StackSpec.foreign_containers())
        )

      settle(engine)
      refute_deploy()
      assert %{status: :takeover, last_error: nil, existing: [%{name: "web-app-1"}]} = stack(engine)

      assert {:ok, _id} = Engine.request(stack(engine).id, :takeover, [], engine)
      {_id, command} = assert_deploy()
      assert spec(command)["adopt"] == true
    end

    test "a first deployment that failed halfway needs no approval", %{engine: engine, clock: clock} do
      report(engine, "nas", [])
      {id, _command} = assert_deploy()
      fail(engine, id, "nas", "no space left")
      advance(clock, 120)
      report(engine, "nas", [container("app")])
      assert_deploy()
    end
  end

  describe "turning GitOps off" do
    test "leaves everything alone and turning it on applies the newest commit", %{engine: engine, repo: repo} do
      deploy_first_version(engine)
      assert Managed.deployed?("nas", "web")
      switch(engine, false)
      refute Managed.deployed?("nas", "web")
      assert Managed.known?("nas", "web")

      GitRepo.commit!(repo, %{"nas/web/compose.yaml" => "v2"})
      report(engine, "nas", [stopped("app")])
      report(engine, "nas", [stopped("app")])
      Engine.update_images([{"nas", "web", "app"}], engine)
      send(engine, :tick)
      settle(engine)
      refute_deploy()
      assert %{enabled?: false, sources: [%{checking?: false}]} = Engine.overview(engine)
      assert {:error, :disabled} = Engine.request(stack(engine).id, :manual, [], engine)

      flush_overviews()
      switch(engine, true)
      # The node reports before Git was read, which must not bring back "v1".
      wait_for_check()
      settle(engine)
      {_id, command} = assert_deploy()
      assert [%{"content" => "v2"}] = spec(command)["files"]
      assert Managed.deployed?("nas", "web")
    end

    test "a repository can be connected and read without deploying it", %{engine: engine, repo: repo} do
      switch(engine, false)
      GitRepo.commit!(repo, %{"nas/web/compose.yaml" => "v1", "nas/db/compose.yaml" => "x"})
      check(engine)
      report(engine, "nas", [])
      refute_deploy()
      assert ["db", "web"] = Enum.map(Engine.overview(engine).stacks, & &1.project)
    end

    test "a running deployment is still recorded", %{engine: engine} do
      report(engine, "nas", [])
      {id, _command} = assert_deploy()
      switch(engine, false)
      succeed(engine, id, "nas", result(["app"]))
      assert %{deployed?: true, current?: true} = stack(engine)
    end

    test "a container the user stopped meanwhile stays stopped", %{engine: engine} do
      deploy_first_version(engine)
      switch(engine, false)
      :ok = Store.hold("nas", "web", "app", "web-app-1")
      assert :unmanaged = Exdock.GitOps.start("nas", "web-app-1")
      assert Store.holds() == []
      :ok = Store.hold("nas", "web", "app", "web-app-1")
      flush_overviews()
      switch(engine, true)
      wait_for_check()
      report(engine, "nas", [stopped("app")])
      report(engine, "nas", [stopped("app")])
      refute_deploy()
      assert %{status: :synced, held: [%{service: "app"}]} = stack(engine)
    end
  end

  test "a secret that cannot be decrypted fails before the node is involved", %{engine: engine, repo: repo} do
    deploy_first_version(engine)
    Application.put_env(:exdock, :sops_command, "/missing/sops")
    on_exit(fn -> Application.delete_env(:exdock, :sops_command) end)
    env = "A=ENC[AES256_GCM,data:x]\nsops_mac=ENC[AES256_GCM,z]"
    GitRepo.commit!(repo, %{"nas/web/compose.yaml" => "v1", "nas/web/.env" => env})
    check(engine)
    refute_deploy()
    assert %{status: :retrying, last_error: "Cannot decrypt .env" <> _} = stack(engine)
  end

  describe "stacks deleted from Git" do
    test "are removed from the node and then forgotten", %{engine: engine, repo: repo} do
      deploy_first_version(engine)
      GitRepo.commit!(repo, %{"nas/other/compose.yaml" => "x"})
      check(engine)
      assert_receive {:command, id, %Command.Stack{action: :remove_stack, project: "web"}}
      succeed(engine, id, "nas", %{"project" => "web", "containers" => []})
      assert Store.stack_for("nas", "web") == nil
    end

    test "wait for approval when the node would become empty", %{engine: engine, repo: repo} do
      deploy_first_version(engine)
      GitRepo.commit!(repo, %{"README.md" => "x"})
      check(engine)
      refute_receive {:command, _id, %Command.Stack{action: :remove_stack}}, 20
      assert %{status: :confirm_removal, id: id} = stack(engine)

      Store.update_stack(Store.stack(id), removal_approved: true)
      Engine.refresh(engine)
      assert_receive {:command, _id, %Command.Stack{action: :remove_stack, project: "web"}}
    end
  end

  describe "image updates" do
    test "pull only the requested services and record both builds", %{engine: engine} do
      deploy_first_version(engine, ["app", "db"])
      Engine.update_images([{"nas", "web", "app"}, {"nas", "unknown", "x"}], engine)
      {id, command} = assert_deploy()
      assert spec(command)["pull"] == ["app"]
      updated = %{wire("app") | "id" => "new", "image_id" => "sha256:new"}

      data = %{
        result(["app", "db"])
        | "previous" => [wire("app"), wire("db")],
          "containers" => [updated, wire("db")]
      }

      succeed(engine, id, "nas", data)

      assert [%{reason: "images", image_changes: [change]} | _] = Store.deployments(Store.stack_for("nas", "web"))
      assert %{"service" => "app", "from_id" => "sha256:app", "to_id" => "sha256:new"} = change
    end

    test "a failed update leaves the stack in sync and reports the error", %{engine: engine} do
      deploy_first_version(engine)
      Engine.update_images([{"nas", "web", "app"}], engine)
      {id, _command} = assert_deploy()
      fail(engine, id, "nas", "registry is down")
      report(engine, "nas", [container("app")])
      assert %{status: :synced, last_error: "registry is down"} = stack(engine)
      refute_deploy()
    end
  end

  test "a caller survives an engine that does not answer", %{engine: engine} do
    :sys.suspend(engine)
    task = Task.async(fn -> Engine.check(:all, engine) end)
    wait_until(fn -> Process.info(engine, :message_queue_len) == {:message_queue_len, 1} end)
    Process.exit(engine, :kill)
    assert Task.await(task) == {:error, :unavailable}
  end

  describe "while the database cannot be written" do
    test "nothing is sent, and the deployment follows later", %{engine: engine, repo: repo} do
      deploy_first_version(engine)
      GitRepo.commit!(repo, %{"nas/web/compose.yaml" => "v2"})
      Store.update_stack(Store.stack_for("nas", "web"), paused: true)
      check(engine)
      Store.update_stack(Store.stack_for("nas", "web"), paused: false)

      block_writes("git_stacks")
      report(engine, "nas", [container("app")])
      refute_deploy()
      assert Engine.request(stack(engine).id, :manual, [], engine) |> elem(0) == :ok
      refute_deploy()

      allow_writes()
      report(engine, "nas", [container("app")])
      {id, _command} = assert_deploy()

      # The outcome is lost, so the next report starts the deployment again.
      block_writes("git_stacks")
      succeed(engine, id, "nas", result(["app"]))
      allow_writes()
      report(engine, "nas", [container("app")])
      assert_deploy()
    end

    test "a repository that cannot be recorded does not stop the engine", %{engine: engine, source: source} do
      block_writes("git_sources")
      :ok = Engine.check(source.id, engine)
      wait_until(fn -> :sys.get_state(engine).checking == %{} end)
      allow_writes()
      check(engine)
      assert [%{last_error: nil}] = Engine.overview(engine).sources
    end
  end

  test "a repository disconnected during a deployment is forgotten quietly", %{engine: engine, source: source} do
    report(engine, "nas", [])
    {id, _command} = assert_deploy()
    Store.delete_source(source)
    succeed(engine, id, "nas", result(["app"]))
    assert %{stacks: [], sources: []} = Engine.overview(engine)
  end

  defp block_writes(table),
    do: Repo.query!("CREATE TRIGGER blocked BEFORE UPDATE ON #{table} BEGIN SELECT RAISE(ABORT, 'disk is full'); END")

  defp allow_writes, do: Repo.query!("DROP TRIGGER blocked")

  defp wait_until(done?, attempts \\ 200) do
    cond do
      done?.() -> :ok
      attempts == 0 -> flunk("the condition was not met")
      true -> receive(do: (:never -> :ok), after: (10 -> wait_until(done?, attempts - 1)))
    end
  end

  defp switch(engine, enabled?) do
    {:ok, _row} = UserSettings.insert(%{Exdock.Domain.UserSettings.default() | gitops_enabled: enabled?})
    Exdock.Events.publish(:settings, %{source: :settings, data: %{}})
    settle(engine)
  end

  defp deploy_first_version(engine, services \\ ["app"]) do
    report(engine, "nas", [])
    {id, _command} = assert_deploy()
    succeed(engine, id, "nas", result(services))
    report(engine, "nas", Enum.map(services, &container/1))
    refute_deploy()
  end

  defp assert_deploy do
    assert_receive {:command, id, %Command.Stack{action: :deploy_stack} = command}, 1_000
    {id, command}
  end

  defp refute_deploy, do: refute_received({:command, _id, %Command.Stack{action: :deploy_stack}})
  defp refute_stop, do: refute_received({:command, _id, %Command.Container{action: :stop_container}})

  defp check(engine) do
    flush_overviews()
    :ok = Engine.check(:all, engine)
    wait_for_check()
    settle(engine)
  end

  defp wait_for_check do
    receive do
      {:exdock_event, :stacks, _revision, %{data: %{sources: [%{checking?: false, checked_at: %DateTime{}}]}}} -> :ok
      {:exdock_event, :stacks, _revision, _data} -> wait_for_check()
    after
      5_000 -> flunk("the repository was not read")
    end
  end

  defp flush_overviews do
    receive do
      {:exdock_event, :stacks, _revision, _data} -> flush_overviews()
    after
      0 -> :ok
    end
  end

  defp stack(engine), do: Enum.find(Engine.overview(engine).stacks, &(&1.project == "web"))
  defp advance(clock, seconds), do: Agent.update(clock, &DateTime.add(&1, seconds))

  defp result(services) do
    %{
      "project" => "web",
      "output" => "done",
      "services" => services,
      "previous" => [],
      "containers" => Enum.map(services, &wire/1)
    }
  end

  defp wire(service) do
    %{
      "id" => "id-" <> service,
      "name" => "web-#{service}-1",
      "service" => service,
      "image" => service <> ":1",
      "image_id" => "sha256:" <> service,
      "state" => "running",
      "restart" => "unless-stopped",
      "exit_code" => 0
    }
  end

  defp container(service) do
    %{
      id: "id-" <> service,
      name: "web-#{service}-1",
      project: "web",
      service: service,
      running?: true,
      exit_code: 0,
      restart: "unless-stopped"
    }
  end

  defp stopped(service), do: %{container(service) | running?: false, exit_code: 137}
end
