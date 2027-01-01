defmodule Exdock.DockerTest.CommandsTest do
  use ExUnit.Case, async: false
  alias Exdock.DockerTest.{Driver, Harness}
  alias Harness, as: H

  setup_all do
    start_supervised!({Registry, keys: :unique, name: Exdock.AgentRegistry})
    start_supervised!({Task.Supervisor, name: Exdock.Client.Connection.TaskSupervisor})
    %{context: Application.fetch_env!(:exdock, :docker_test_context)}
  end

  for mode <- [:adapter, :release] do
    @mode mode
    describe "#{mode} commands against real Docker" do
      @tag mode: mode
      test "start, stop and restart preserve container identity", %{context: context} do
        name = fixture!(context)
        before = H.inspect!(context, name)
        assert :ok = Driver.command(context, @mode, :stop, name)
        refute H.inspect!(context, name)["State"]["Running"]
        assert :ok = Driver.command(context, @mode, :stop, name)
        assert :ok = Driver.command(context, @mode, :start, name)
        H.ready!(context, name, "a")
        started = H.inspect!(context, name)["State"]["StartedAt"]
        assert :ok = Driver.command(context, @mode, :start, name)
        assert :ok = Driver.command(context, @mode, :restart, name)
        H.ready!(context, name, "a")
        after_restart = H.inspect!(context, name)
        assert after_restart["Id"] == before["Id"]
        assert after_restart["State"]["StartedAt"] != started
        assert_data!(context, name)
      end

      if mode == :release do
        @tag mode: :release
        test "a stop submitted during recreation runs against the replacement", %{context: context} do
          name = fixture!(context, healthcheck: false)
          before = H.inspect!(context, name)
          assert :ok = Driver.recreate_then_stop(context, name)
          current = H.inspect!(context, name)
          assert current["Id"] != before["Id"]
          refute current["State"]["Running"]
          assert :ok = Driver.command(context, :release, :start, name)
          H.ready!(context, name, "a")
          assert_data!(context, name)
        end

        @tag mode: :release
        test "reconnect defers runtime replacement until active recreation finishes", %{context: context} do
          name = fixture!(context, stop_timeout: 35)
          before = H.inspect!(context, name)
          assert {:error, _} = Driver.recreate_across_disconnect(context, name)
          H.ready!(context, name, "a")
          current = H.inspect!(context, name)
          assert current["Id"] != before["Id"]
          assert_preserved!(before, current)
          assert_data!(context, name)
          assert_old_deleted!(context, before["Id"])
          Driver.await_container_snapshot!(context, name, current["Id"])
          assert :ok = Driver.command(context, :release, :restart, name)
          H.ready!(context, name, "a")
        end
      end

      @tag mode: mode
      test "pull changes the local image without replacing a running container", %{context: context} do
        name = fixture!(context)
        before = H.inspect!(context, name)
        publish_new_image!(context)
        assert :ok = Driver.command(context, @mode, :pull, H.tag())
        assert image_id!(context, H.tag()) == image_id!(context, "fixture:b")
        after_pull = H.inspect!(context, name)
        assert after_pull["Id"] == before["Id"]
        assert after_pull["Image"] == before["Image"]
        H.ready!(context, name, "a")
      end

      @tag mode: mode
      test "native restart preserves an auto-removing container and its data", %{context: context} do
        name = fixture!(context, auto_remove: true)
        before = H.inspect!(context, name)
        assert before["HostConfig"]["AutoRemove"]
        assert :ok = Driver.command(context, @mode, :restart, name)
        H.ready!(context, name, "a")
        current = H.inspect!(context, name)
        assert current["Id"] == before["Id"]
        assert current["HostConfig"]["AutoRemove"]
        assert current["State"]["StartedAt"] != before["State"]["StartedAt"]
        assert_data!(context, name)
      end

      for volume <- [:anonymous, :named] do
        @volume volume
        @tag mode: mode
        test "recreate preserves #{@volume} volume data and configuration", %{context: context} do
          name = fixture!(context, volume: @volume)
          before = H.inspect!(context, name)
          assert :ok = Driver.command(context, @mode, :recreate, name)
          H.ready!(context, name, "a")
          after_recreate = H.inspect!(context, name)
          assert after_recreate["Id"] != before["Id"]
          assert after_recreate["Image"] == before["Image"]
          assert_preserved!(before, after_recreate)
          assert_data!(context, name)
          assert_old_deleted!(context, before["Id"])
        end
      end

      @tag mode: mode
      test "update pulls a changed tag and serves the new application version", %{context: context} do
        name = fixture!(context)
        before = H.inspect!(context, name)
        publish_new_image!(context)
        assert :ok = Driver.command(context, @mode, :update, name)
        H.ready!(context, name, "b")
        updated = H.inspect!(context, name)
        assert updated["Id"] != before["Id"]
        assert updated["Image"] == image_id!(context, "fixture:b")
        assert_preserved!(before, updated)
        assert_data!(context, name)
        assert_old_deleted!(context, before["Id"])
      end

      @tag mode: mode
      test "update uses the changed defaults of the new image and keeps own settings", %{context: context} do
        name = fixture!(context, env: ["OWN_SETTING=mine"])
        H.publish!(context, "c")
        H.docker!(context, ["tag", "fixture:a", H.tag()])
        assert :ok = Driver.command(context, @mode, :update, name)
        H.ready!(context, name, "c")
        config = H.inspect!(context, name)["Config"]
        assert "FIXTURE_SETTING=changed" in config["Env"]
        assert "OWN_SETTING=mine" in config["Env"]
        assert config["Labels"]["exdock.test.fixture"] == "changed"
        assert_data!(context, name)
      end

      @tag mode: mode
      test "update repairs a container that is in a crash loop", %{context: context} do
        name = "fixture-loop-" <> Base.encode16(:crypto.strong_rand_bytes(5), case: :lower)
        on_exit(fn -> H.remove!(context, name) end)
        H.publish!(context, "exits")
        H.docker!(context, ["run", "-d", "--name", name, "--restart", "always", H.tag()])

        # Docker waits longer after every restart, so the state no longer changes during the update.
        H.eventually!(
          fn ->
            container = H.inspect!(context, name)
            container["RestartCount"] >= 5 and container["State"]["Status"] == "restarting" and {:ok, true}
          end,
          "#{name} restarting"
        )

        H.publish!(context, "a")
        assert :ok = Driver.command(context, @mode, :update, name)
        H.ready!(context, name, "a")
        assert H.inspect!(context, name)["HostConfig"]["RestartPolicy"]["Name"] == "always"
      end

      @tag mode: mode
      test "update keeps a container in the network of another container", %{context: context} do
        other = "fixture-network-" <> Base.encode16(:crypto.strong_rand_bytes(5), case: :lower)
        on_exit(fn -> H.remove!(context, other) end)
        H.docker!(context, ["run", "-d", "--name", other, "--stop-timeout", "1", "fixture:a", "sleep", "3600"])
        name = fixture!(context, network: {:container, other})
        before = H.inspect!(context, name)
        publish_new_image!(context)
        assert :ok = Driver.command(context, @mode, :update, name)
        H.ready!(context, name, "b")
        updated = H.inspect!(context, name)
        assert updated["Id"] != before["Id"]
        assert updated["HostConfig"]["NetworkMode"] == before["HostConfig"]["NetworkMode"]
        assert_data!(context, name)
      end

      @tag mode: mode
      test "similar bind paths preserve anonymous volume identity and data", %{context: context} do
        name = fixture!(context, volume: :prefix)
        before = H.inspect!(context, name)
        assert :ok = Driver.command(context, @mode, :recreate, name)
        H.ready!(context, name, "a")
        assert_preserved!(before, H.inspect!(context, name))
        assert "/data:/backup" in H.inspect!(context, name)["HostConfig"]["Binds"]
        assert_data!(context, name)
      end

      @tag mode: mode
      test "recreates a container launched by image ID", %{context: context} do
        name = fixture!(context, image: image_id!(context, "fixture:a"))
        before = H.inspect!(context, name)
        assert :ok = Driver.command(context, @mode, :recreate, name)
        H.ready!(context, name, "a")
        recreated = H.inspect!(context, name)
        assert recreated["Id"] != before["Id"]
        assert recreated["Image"] == before["Image"]
        assert_data!(context, name)
      end

      @tag mode: mode
      test "untagged local images remain visible and their containers remain manageable", %{context: context} do
        seed = fixture!(context)
        id = H.docker!(context, ["commit", "--change", "LABEL exdock.test.untagged=#{seed}", seed])
        image = H.inspect!(context, id)
        assert (image["RepoTags"] || []) == []
        assert (image["RepoDigests"] || []) == []

        if @mode == :adapter do
          assert {:ok, {_containers, images}} = Exdock.ClientLib.Jobs.node_refresh("dangling-refresh", retrieve_resources: false)
          assert images.errored == []
          assert Enum.any?(images.ok, &(&1.id == id and &1.tags == [] and &1.repo_digests == []))
        end

        name = fixture!(context, image: id)

        if @mode == :adapter do
          assert {:ok, {containers, images}} = Exdock.ClientLib.Jobs.node_refresh("untagged-refresh", retrieve_resources: false)
          assert images.errored == []
          assert Enum.any?(images.ok, &(&1.id == id and &1.tags == []))
          assert Enum.any?(containers.ok, &(&1.name == name and &1.image_id == id))
        end

        assert :ok = Driver.command(context, @mode, :restart, name)
        H.ready!(context, name, "a")
        assert :ok = Driver.command(context, @mode, :recreate, name)
        H.ready!(context, name, "a")
        assert H.inspect!(context, name)["Image"] == id
        assert_data!(context, name)
        if @mode == :release, do: Driver.await_container_snapshot!(context, name, H.inspect!(context, name)["Id"])
      end

      # Takes over 30 seconds, and does not depend on how the command arrives.
      if mode == :adapter do
        @tag mode: mode
        test "a replacement with Docker's default health check interval is kept", %{context: context} do
          name = fixture!(context)
          before = H.inspect!(context, name)
          H.publish!(context, "slow-health")
          H.docker!(context, ["tag", "fixture:a", H.tag()])
          assert :ok = Driver.command(context, @mode, :update, name)
          H.ready!(context, name, "b")
          updated = H.inspect!(context, name)
          refute updated["Id"] == before["Id"]
          assert updated["State"]["Health"]["Status"] == "healthy"
          assert_data!(context, name)
        end
      end

      for failure <- [:unhealthy, :exits] do
        @failure failure
        @tag mode: mode
        test "a replacement that #{@failure} after start rolls back", %{context: context} do
          name = fixture!(context, healthcheck: @failure != :exits)
          before = H.inspect!(context, name)
          H.publish!(context, Atom.to_string(@failure))
          H.docker!(context, ["tag", "fixture:a", H.tag()])
          assert {:error, _} = Driver.command(context, @mode, :update, name)
          H.ready!(context, name, "a")
          restored = H.inspect!(context, name)
          assert restored["Id"] == before["Id"]
          assert_data!(context, name)
          assert H.docker!(context, ["ps", "-a", "--filter", "name=#{name}", "--format", "{{.Names}}"]) == name
        end
      end

      @tag mode: mode
      test "failed pull leaves the original container running", %{context: context} do
        name = fixture!(context)
        before = H.inspect!(context, name)
        # A nonexistent registry reference must fail, even on an HTTP 200 stream.
        assert {:error, _} = Driver.command(context, @mode, :pull, "127.0.0.1:5001/missing:never")
        assert H.inspect!(context, name)["Id"] == before["Id"]
        H.ready!(context, name, "a")
        assert_data!(context, name)
      end

      @tag mode: mode
      test "a failed update pull prevents recreation", %{context: context} do
        name = fixture!(context)
        before = H.inspect!(context, name)

        H.docker!(context, [
          "exec",
          "suite-registry",
          "rm",
          "-rf",
          "/var/lib/registry/docker/registry/v2/repositories/exdock-fixture/_manifests/tags/rolling"
        ])

        assert {:error, _} = Driver.command(context, @mode, :update, name)
        assert H.inspect!(context, name)["Id"] == before["Id"]
        H.ready!(context, name, "a")
        assert_data!(context, name)
      end

      @tag mode: mode
      test "failed replacement start restores the original container", %{context: context} do
        name = fixture!(context)
        before = H.inspect!(context, name)
        H.publish!(context, "broken")
        H.docker!(context, ["tag", "fixture:a", H.tag()])
        assert {:error, _} = Driver.command(context, @mode, :update, name)
        H.ready!(context, name, "a")
        restored = H.inspect!(context, name)
        assert restored["Id"] == before["Id"]
        assert_preserved!(before, restored)
        assert_data!(context, name)
        remaining = H.docker!(context, ["ps", "-a", "--filter", "name=#{name}", "--format", "{{.Names}}"])
        assert remaining == name
      end

      @tag mode: mode
      test "recreates a stopped container without starting it", %{context: context} do
        name = fixture!(context)
        before = H.inspect!(context, name)
        assert :ok = Driver.command(context, @mode, :stop, name)
        assert :ok = Driver.command(context, @mode, :recreate, name)
        recreated = H.inspect!(context, name)
        assert recreated["Id"] != before["Id"]
        refute recreated["State"]["Running"]
        assert :ok = Driver.command(context, @mode, :start, name)
        H.ready!(context, name, "a")
        assert_data!(context, name)
      end

      @tag mode: mode
      test "recreates a host-network container", %{context: context} do
        name = fixture!(context, network: :host)
        before = H.inspect!(context, name)
        assert :ok = Driver.command(context, @mode, :recreate, name)
        H.ready!(context, name, "a")
        recreated = H.inspect!(context, name)
        assert recreated["Id"] != before["Id"]
        assert recreated["HostConfig"]["NetworkMode"] == "host"
        assert_data!(context, name)
      end

      @tag mode: mode
      test "recreation preserves an explicitly published host port", %{context: context} do
        H.publish!(context, "a")
        name = "fixture-port-" <> Base.encode16(:crypto.strong_rand_bytes(5), case: :lower)
        on_exit(fn -> H.remove!(context, name) end)

        H.docker!(context, [
          "run",
          "-d",
          "--name",
          name,
          "--network",
          "suite-net",
          "--restart",
          "unless-stopped",
          "--stop-timeout",
          "1",
          "-p",
          "127.0.0.1:18080:8080",
          H.tag()
        ])

        H.ready!(context, name, "a")
        before = H.inspect!(context, name)
        assert :ok = Driver.command(context, @mode, :recreate, name)
        H.ready!(context, name, "a")
        recreated = H.inspect!(context, name)
        assert recreated["Id"] != before["Id"]
        assert recreated["NetworkSettings"]["Ports"] == before["NetworkSettings"]["Ports"]
        assert recreated["HostConfig"]["RestartPolicy"] == before["HostConfig"]["RestartPolicy"]
      end
    end
  end

  defmodule PlainWire do
    def encode_result("node_refresh", {containers, images}),
      do: %{"containers" => %{"ok" => containers.ok}, "images" => %{"ok" => images.ok}}
  end

  # The watcher runs in this VM. A release agent runs its own.
  @tag mode: :adapter
  test "live updates report outside changes from the real event stream", %{context: context} do
    alias Exdock.ClientLib.Jobs.Context

    name = fixture!(context)
    engine = Context.new(Exdock.Docker.Engine.Local)
    start_supervised!({Exdock.ClientLib, {"docker-test-node", self(), nil, PlainWire, engine}})
    on_exit(fn -> Application.delete_env(:exdock_client, Exdock.ClientLib.DockerWatcher) end)
    Exdock.ClientLib.watch_docker(%{"enabled" => true})
    assert_receive {:"$gen_cast", {:client_message, {:docker_change, %{"status" => "live"}}}}, 10_000

    H.docker!(context, ["stop", name])
    assert await_change!(fn change -> Enum.find(change["containers"], &(&1.name == name and not &1.is_running)) end)

    H.docker!(context, ["tag", "fixture:a", "live-updates:new"])
    assert await_change!(fn change -> Enum.find(change["images"], &("live-updates:new" in &1.tags)) end)
    H.docker!(context, ["rmi", "live-updates:new"])
    assert await_change!(fn change -> Enum.find(change["images"], &("live-updates:new" not in &1.tags)) end)

    id = H.inspect!(context, name)["Id"]
    H.docker!(context, ["rm", name])
    assert await_change!(fn change -> id in change["removed_containers"] end)
  end

  @tag mode: :release
  test "the agent runs few threads and leaves unused libraries unloaded", %{context: context} do
    threads = "Enum.map([:schedulers, :dirty_cpu_schedulers, :dirty_io_schedulers], &:erlang.system_info/1)"
    assert {:ok, [2, 2, 2]} = Driver.agent_rpc(context, threads, 10)
    # The agent never manages a Docker Swarm.
    assert {:ok, false} = Driver.agent_rpc(context, ":code.is_loaded(DockerEngineAPI.Api.Swarm)", 10)
  end

  @tag mode: :release
  test "the server runs few threads and has no Docker API client", %{context: context} do
    threads = "Enum.map([:schedulers, :dirty_cpu_schedulers, :dirty_io_schedulers], &:erlang.system_info/1)"
    assert {:ok, [4, 4, 4]} = Driver.rpc(context, threads, 10)
    assert {:ok, false} = Driver.rpc(context, "Code.ensure_loaded?(DockerEngineAPI.Api.Container)", 10)
    # The mode of the VM: modules are loaded on first use.
    assert {:ok, "interactive"} = Driver.rpc(context, "to_string(:code.get_mode())", 10)
  end

  # The cookie of a release is part of the image, so distribution would let everyone
  # who can reach the container run code in it.
  @tag mode: :release
  test "the server image opens no port except the web interface and the agent port", %{context: context} do
    name = "suite-default-server"
    secret = fn bytes -> Base.encode64(:crypto.strong_rand_bytes(bytes)) end

    settings = [
      "AUTH_KEY=#{secret.(32)}",
      "SECRET_KEY_BASE=#{secret.(64)}",
      "DB_VAULT_KEY=#{secret.(32)}",
      "UI_EMAIL=integration@example.com",
      "UI_PASSWORD=integration-test-password",
      "PHX_HOST=localhost"
    ]

    on_exit(fn -> H.docker(context, ["rm", "-fv", name]) end)
    # Docker's own name server listens inside containers of other networks.
    arguments = ["run", "-d", "--name", name, "--network", "bridge"] ++ Enum.flat_map(settings, &["-e", &1])
    H.docker!(context, arguments ++ ["suite-server:local"])

    # The web interface starts last.
    ports =
      H.eventually!(
        fn ->
          ports = listening_ports(context, name)
          4000 in ports and {:ok, ports}
        end,
        "the web interface of #{name}",
        60_000
      )

    assert ports == [4000, 5000]
  end

  @tag mode: :release
  test "the server follows outside changes without a refresh", %{context: context} do
    refreshes = Driver.refresh_count(context)
    name = fixture!(context)
    Driver.await_live_state!(context, name, "running")
    H.docker!(context, ["stop", name])
    Driver.await_live_state!(context, name, "stopped")
    H.docker!(context, ["rm", name])
    Driver.await_live_state!(context, name, "missing")
    assert Driver.refresh_count(context) == refreshes
  end

  @tag mode: :adapter
  test "periodic statistics come from the real stats of running containers", %{context: context} do
    alias Exdock.ClientLib.{Jobs.Context, StatsCollector}

    name = fixture!(context)
    stopped = fixture!(context)
    H.docker!(context, ["stop", stopped])
    engine = Context.new(Exdock.Docker.Engine.Local)
    start_supervised!({Exdock.ClientLib, {"docker-test-node", self(), nil, PlainWire, engine}})
    on_exit(fn -> Application.delete_env(:exdock_client, StatsCollector) end)
    Exdock.ClientLib.collect_stats(%{"enabled" => true, "interval_seconds" => 5})

    for _round <- 1..2 do
      assert_receive {:"$gen_cast", {:client_message, {:container_stats, message}}}, 15_000
      assert Exdock.Protocol.Message.valid_container_stats?(message)
      refute Enum.any?(message["samples"], &(&1["name"] == stopped))
      assert %{"sample" => sample} = Enum.find(message["samples"], &(&1["name"] == name))
      assert sample["cpu_stats"]["cpu_usage"]["total_usage"] > 0
      assert sample["memory_stats"]["usage"] > 0
      assert sample["pids_stats"]["current"] > 0
      assert map_size(sample["networks"]) > 0
    end
  end

  @tag mode: :release
  test "the server stores metrics while the setting is on and keeps them afterwards", %{context: context} do
    name = fixture!(context)
    on_exit(fn -> Driver.collect_metrics!(context, false) end)
    Driver.collect_metrics!(context, true)
    series = Driver.await_metrics!(context, name)

    # Everything is measured, except for the CPU limit that not every host reports.
    for {field, points} <- series, field != "cpu_throttled_ns", do: assert(points > 0, "no points for #{field}")
    assert H.docker!(context, ["exec", "suite-server", "ls", "/metrics"]) =~ "VERSION"

    Driver.collect_metrics!(context, false)
    assert Driver.await_metrics!(context, name)["pids"] >= series["pids"]
  end

  defp listening_ports(context, name) do
    sockets = H.docker!(context, ["exec", name, "cat", "/proc/net/tcp", "/proc/net/tcp6"])

    # The state 0A means listening.
    for([_all, port] <- Regex.scan(~r/^\s*\d+: [0-9A-F]+:([0-9A-F]{4}) \S+ 0A /m, sockets), do: String.to_integer(port, 16))
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp await_change!(find) do
    assert_receive {:"$gen_cast", {:client_message, {:docker_change, %{"status" => "change", "changes" => change}}}}, 10_000
    find.(change) || await_change!(find)
  end

  defp fixture!(context, opts \\ []) do
    name = H.create!(context, opts)
    on_exit(fn -> H.remove!(context, name) end)
    name
  end

  defp publish_new_image!(context) do
    H.publish!(context, "b")
    # Restore A locally so the production pull must actually resolve the tag.
    H.docker!(context, ["tag", "fixture:a", H.tag()])
    assert image_id!(context, H.tag()) == image_id!(context, "fixture:a")
  end

  defp image_id!(context, tag), do: H.docker!(context, ["image", "inspect", "--format", "{{.Id}}", tag])

  defp assert_data!(context, name), do: assert(H.docker!(context, ["exec", name, "cat", "/data/sentinel"]) == "preserved")

  defp assert_old_deleted!(context, id) do
    assert {_, status} = H.docker(context, ["inspect", id])
    assert status != 0
  end

  defp assert_preserved!(before, after_recreate) do
    assert after_recreate["Name"] == before["Name"]

    for key <- ["Env", "Cmd", "Labels", "ExposedPorts", "Healthcheck", "StopTimeout"] do
      assert after_recreate["Config"][key] == before["Config"][key]
    end

    assert after_recreate["HostConfig"]["PortBindings"] == before["HostConfig"]["PortBindings"]

    assert get_in(after_recreate, ["NetworkSettings", "Networks", "suite-net", "Aliases"]) ==
             get_in(before, ["NetworkSettings", "Networks", "suite-net", "Aliases"])

    assert volume_name(after_recreate) == volume_name(before)
  end

  defp volume_name(container) do
    container["Mounts"] |> Enum.find(&(&1["Destination"] == "/data")) |> Map.fetch!("Name")
  end
end
