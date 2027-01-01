defmodule Exdock.DockerTest.StacksTest do
  # From a commit to running containers: a Git host, the released server and agent,
  # and Docker Compose. Only the release suite has these.
  use ExUnit.Case, async: false
  alias Exdock.DockerTest.{Driver, GitServer}
  alias Exdock.DockerTest.Harness, as: H

  @moduletag mode: :release
  @node "docker-test-node"
  @deploy_timeout 60_000

  setup do
    context = Application.fetch_env!(:exdock, :docker_test_context)
    project = "stack-" <> Base.encode16(:crypto.strong_rand_bytes(5), case: :lower)

    on_exit(fn ->
      for source <- sources(context, project), do: rpc!(context, "Exdock.Operations.disconnect_repository(#{source})")
      ids = H.docker!(context, ["ps", "-aq", "--filter", "label=com.docker.compose.project=#{project}"])
      for id <- String.split(ids), do: H.docker!(context, ["rm", "-fv", id])
      H.docker(context, ["volume", "rm", "#{project}_data"])
    end)

    %{context: context, project: project, container: "#{project}-web-1"}
  end

  test "a stack is deployed with its secrets, follows commits, and is removed without its volume",
       %{context: context, project: project, container: container} do
    secret = "secret-" <> Base.encode16(:crypto.strong_rand_bytes(12))
    env = [{path(project, ".env"), "PASSWORD=#{secret}\n"}]
    encrypt = [encrypt: [path(project, ".env")]]

    GitServer.commit!(context, project, stack(project, "1", env_file: ".env") ++ env, encrypt)
    connect!(context, project)
    first = await_stack!(context, project, "synced")
    H.ready!(context, container, "1")
    assert first["error"] == nil
    assert "PASSWORD=#{secret}" in H.inspect!(context, container)["Config"]["Env"]
    H.docker!(context, ["exec", container, "sh", "-c", "printf preserved > /data/sentinel"])
    before = H.inspect!(context, container)["Id"]

    GitServer.commit!(context, project, stack(project, "2", env_file: ".env") ++ env, encrypt)
    check!(context, project)
    H.ready!(context, container, "2")
    await_stack!(context, project, "synced")
    assert H.inspect!(context, container)["Id"] != before
    assert H.docker!(context, ["exec", container, "cat", "/data/sentinel"]) == "preserved"

    # What Exdock shows and logs has the encrypted form at most.
    shown = rpc!(context, "inspect({Exdock.ReadModel.stacks(), Exdock.ReadModel.stack_files(#{first["id"]})}, limit: :infinity)")
    assert shown =~ "ENC[AES256_GCM,"
    refute shown =~ secret
    for name <- ["suite-server", "suite-agent"], do: refute(H.docker!(context, ["logs", name]) =~ secret)
    assert [["update", nil], ["update", nil]] = history(context, first["id"])

    # A commit that removes everything from a node needs an approval.
    GitServer.commit!(context, project, [{"README.md", "empty"}])
    check!(context, project)
    await_stack!(context, project, "confirm_removal")
    H.ready!(context, container, "2")
    rpc!(context, "Exdock.Operations.approve_stack_removal(#{first["id"]})")
    H.eventually!(fn -> containers(context, project) == [] and {:ok, true} end, "removal of #{project}", @deploy_timeout)
    assert H.docker!(context, ["volume", "ls", "-q", "--filter", "name=#{project}_data"]) == "#{project}_data"
  end

  test "a failed deployment changes nothing and the next commit repairs it",
       %{context: context, project: project, container: container} do
    GitServer.commit!(context, project, stack(project, "1"))
    connect!(context, project)
    await_stack!(context, project, "synced")
    H.ready!(context, container, "1")
    before = H.inspect!(context, container)["Id"]

    # The mounted page is part of the commit, so it shows whether the files were put back.
    [_compose, page] = stack(project, "2")
    GitServer.commit!(context, project, [{path(project, "compose.yaml"), "services: {web: {imagee: fixture:a}}"}, page])
    check!(context, project)
    assert await_stack!(context, project, "retrying")["error"] =~ "imagee"
    H.ready!(context, container, "1")
    assert H.inspect!(context, container)["Id"] == before

    GitServer.commit!(context, project, stack(project, "1", image: "127.0.0.1:5001/missing:never"))
    check!(context, project)
    assert await_stack!(context, project, "retrying", &(not (&1["error"] =~ "imagee")))["error"] =~ "missing"
    H.ready!(context, container, "1")
    assert H.inspect!(context, container)["Id"] == before

    # Reverting the commit puts the files of the running version back.
    broken = [{path(project, "compose.yaml"), compose(image: "127.0.0.1:5001/missing:never")}, page]
    GitServer.commit!(context, project, broken)
    check!(context, project)
    await_stack!(context, project, "retrying", &(&1["error"] =~ "missing"))
    H.eventually!(fn -> node_page(context, project) == "2" and {:ok, true} end, "the files of the failed deployment")

    GitServer.commit!(context, project, stack(project, "1"))
    check!(context, project)
    assert await_stack!(context, project, "synced")["error"] == nil
    assert node_page(context, project) == "1"
    H.ready!(context, container, "1")

    GitServer.commit!(context, project, stack(project, "3"))
    check!(context, project)
    assert await_stack!(context, project, "synced")["error"] == nil
    H.ready!(context, container, "3")
  end

  test "existing containers are only replaced after a takeover, and keep their volume",
       %{context: context, project: project, container: container} do
    # The same stack, started by something else than Exdock.
    file = Path.join(context.artifacts, "#{project}.yaml")
    File.write!(file, compose(mount_page: false))
    H.docker!(context, ["cp", file, "suite-agent:/tmp/#{project}.yaml"])
    H.docker!(context, ["exec", "suite-agent", "docker", "compose", "-p", project, "-f", "/tmp/#{project}.yaml", "up", "-d"])
    H.ready!(context, container, "a")
    H.docker!(context, ["exec", container, "sh", "-c", "printf preserved > /data/sentinel"])
    before = H.inspect!(context, container)["Id"]

    GitServer.commit!(context, project, stack(project, "1"))
    connect!(context, project)
    # The server may read Git before it knows the containers. The agent then refuses.
    stack = await_stack!(context, project, "takeover")
    H.ready!(context, container, "a")

    rpc!(context, "elem(Exdock.Operations.preview_stack(#{stack["id"]}), 0)")
    assert await_stack!(context, project, "takeover", &(&1["preview"] != "nil"))["preview"] =~ container
    assert H.inspect!(context, container)["Id"] == before

    assert rpc!(context, "elem(Exdock.Operations.take_over_stack(#{stack["id"]}), 0)") == "ok"
    await_stack!(context, project, "synced")
    H.ready!(context, container, "1")
    assert H.docker!(context, ["exec", container, "cat", "/data/sentinel"]) == "preserved"
  end

  test "outside changes are repaired, but a container stopped in Exdock stays stopped",
       %{context: context, project: project, container: container} do
    GitServer.commit!(context, project, stack(project, "1"))
    connect!(context, project)
    await_stack!(context, project, "synced")
    H.ready!(context, container, "1")

    H.docker!(context, ["rm", "-f", container])
    H.eventually!(fn -> containers(context, project) == [container] and {:ok, true} end, "repair of #{project}", @deploy_timeout)
    H.ready!(context, container, "1")
    await_stack!(context, project, "synced")
    Driver.await_live_state!(context, container, "running")

    rpc!(context, "elem(Exdock.Operations.stop_container(#{inspect(@node)}, #{inspect(container)}), 0)")
    Driver.await_live_state!(context, container, "stopped")
    GitServer.commit!(context, project, stack(project, "2"))
    check!(context, project)
    await_stack!(context, project, "synced", & &1["current"])
    refute H.inspect!(context, container)["State"]["Running"]

    rpc!(context, "elem(Exdock.Operations.start_container(#{inspect(@node)}, #{inspect(container)}), 0)")
    H.ready!(context, container, "2")
  end

  test "a stack above the limit of older agents arrives complete and leaves the agent's memory",
       %{context: context, project: project, container: container} do
    large =
      "head -c 40000000 /dev/urandom > #{path(project, "www/large")}; sha256sum < #{path(project, "www/large")} > /tmp/#{project}"

    GitServer.commit!(context, project, stack(project, "1"), run: large)
    connect!(context, project)
    await_stack!(context, project, "synced")
    H.ready!(context, container, "1")

    assert H.docker!(context, ["exec", container, "sh", "-c", "sha256sum < /www/large"]) ==
             GitServer.shell!(context, "cat /tmp/#{project}")

    H.eventually!(
      fn ->
        {:ok, bytes} = Driver.agent_rpc(context, ":erlang.memory(:binary)", 10)
        bytes < 10_000_000 and {:ok, bytes}
      end,
      "the agent to release the files"
    )
  end

  defp node_page(context, project),
    do: H.docker!(context, ["exec", "suite-agent", "cat", "/opt/exdock/stacks/#{project}/www/index.html"])

  defp stack(project, page, opts \\ []),
    do: [{path(project, "compose.yaml"), compose(opts)}, {path(project, "www/index.html"), page}]

  defp path(project, file), do: "#{@node}/#{project}/#{file}"

  defp compose(opts) do
    env_file = if file = opts[:env_file], do: "env_file: #{file}"
    page = if Keyword.get(opts, :mount_page, true), do: "- ./www:/www:ro"

    """
    services:
      web:
        image: #{Keyword.get(opts, :image, "fixture:a")}
        restart: unless-stopped
        stop_grace_period: 1s
        #{env_file}
        volumes:
          - data:/data
          #{page}
    volumes:
      data:
    """
  end

  defp connect!(context, project) do
    attrs = inspect(%{"url" => GitServer.url(project), "token" => GitServer.token()})
    assert rpc!(context, "elem(Exdock.Operations.connect_repository(#{attrs}), 0)") == "ok"
  end

  defp check!(context, project) do
    [source] = sources(context, project)
    rpc!(context, "Exdock.Operations.check_repositories(#{source})")
  end

  defp sources(context, project),
    do:
      rpc!(
        context,
        "for source <- Exdock.ReadModel.stacks().sources, source.url == #{inspect(GitServer.url(project))}, do: source.id"
      )

  defp history(context, id),
    do: rpc!(context, "for entry <- Exdock.ReadModel.stack_history(#{id}), do: [entry.reason, entry.error]")

  defp containers(context, project) do
    filter = "label=com.docker.compose.project=#{project}"
    context |> H.docker!(["ps", "--filter", filter, "--format", "{{.Names}}"]) |> String.split()
  end

  # The status of the last commit counts only once the server has read it, which `check!` starts.
  defp await_stack!(context, project, status, ready? \\ fn _stack -> true end) do
    expression = """
    overview = Exdock.ReadModel.stacks()
    reading = Enum.any?(overview.sources, & &1.checking?)
    for stack <- overview.stacks, stack.project == #{inspect(project)}, not reading and is_nil(stack.operation) do
      %{id: stack.id, status: stack.status, error: stack.last_error, current: stack.current?, preview: inspect(stack.preview, limit: :infinity, printable_limit: :infinity)}
    end
    """

    H.eventually!(
      fn ->
        case rpc!(context, expression) do
          [%{"status" => ^status} = stack] -> ready?.(stack) and {:ok, stack}
          _other -> false
        end
      end,
      "stack #{project} to be #{status}",
      @deploy_timeout
    )
  end

  defp rpc!(context, code) do
    {:ok, value} = Driver.rpc(context, code, 15)
    value
  end
end
