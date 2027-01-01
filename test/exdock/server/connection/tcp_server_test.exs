defmodule Exdock.Server.Connection.TCPServerTest do
  use ExUnit.Case, async: false

  alias Exdock.Protocol.StackSpec
  alias Exdock.Server.Connection.{SelfCert, TCPServer}
  alias Exdock.Server.Connection.TCPServer.ClientRegistry
  alias Exdock.Server.Jobs.Job

  @job %Job{id: "job-id", name: :container_start, parameters: ["container"]}

  setup do
    # Lifecycle messages for the state owner are observed by the test.
    Process.register(self(), Exdock.Runtime.Coordinator)
    :ok
  end

  describe "with a listener" do
    setup do
      {certificate, key} = SelfCert.generate()

      agents =
        start_supervised!(
          {NodeWire.Server,
           protocols: [Exdock.Wire.V1],
           handler: Exdock.Server.Connection.Native.Handler,
           handler_args: %{token: :crypto.hash(:sha256, "recovery-auth") |> Base.encode16()},
           phases: Exdock.Wire.Phases.server(),
           lifecycle_observer: TCPServer,
           limits: Exdock.Wire.Limits.limits(),
           send_timeout_ms: Exdock.Wire.Limits.send_timeout_ms(),
           transport: {:tls, [port: 0, options: [cert: certificate, key: key]]}}
        )

      start_supervised!({TCPServer, name: TCPServer, server: agents})
      start_supervised!({ClientRegistry, server: agents})
      %{agents: agents}
    end

    test "sends commands only to connected agents", %{agents: agents} do
      assert TCPServer.connected_clients() == %{}
      assert ClientRegistry.fetch("node-a") == :error
      assert {:error, :node_not_connected} = TCPServer.send_command("node-a", @job)

      start_agent(agents)
      assert_receive {:"$gen_cast", {:node_is_up, "node-a", %{"platform" => "linux/amd64", "otp_release" => "29"}}}, 3_000

      assert %{"node-a" => handler} = TCPServer.connected_clients()
      assert ClientRegistry.fetch("node-a") == {:ok, handler}
      assert :ok = TCPServer.send_command("node-a", @job)
      assert_receive {:command_accepted, %{"id" => "job-id", "kind" => "container_start"}}, 1_000

      assert {:error, :node_not_connected} = TCPServer.send_command("node-b", @job)
    end

    test "asks a connected agent to follow Docker events", %{agents: agents} do
      start_agent(agents)
      assert_receive {:"$gen_cast", {:node_is_up, "node-a", %{"docker_events" => true}}}, 3_000

      :ok = TCPServer.watch_docker("node-b", true)
      :ok = TCPServer.watch_docker("node-a", true)
      assert_receive {:docker_events, settings}, 1_000
      assert settings == %{"enabled" => true}
    end

    test "asks a connected agent to send statistics", %{agents: agents} do
      start_agent(agents)
      assert_receive {:"$gen_cast", {:node_is_up, "node-a", %{"container_stats" => true}}}, 3_000

      :ok = TCPServer.collect_stats("node-a", true, 10)
      assert_receive {:collect_stats, %{"enabled" => true, "interval_seconds" => 10}}, 1_000
    end

    test "reports agents as down when NodeWire loses its registrations", %{agents: agents} do
      start_agent(agents)
      assert_receive {:"$gen_cast", {:node_is_up, "node-a", _metadata}}, 3_000

      Process.exit(NodeWire.Server.child(agents, NodeWire.Server.Registry), :kill)
      assert_receive {:"$gen_cast", {:node_is_down, "node-a"}}, 1_000

      # The port is random, so the agent can't follow the listener to its new one.
      stop_supervised!(NodeWire.Client)
      start_agent(agents)
      assert_receive {:"$gen_cast", {:node_is_up, "node-a", _metadata}}, 3_000
    end

    test "an invalid command fails alone and keeps every agent connected", %{agents: agents} do
      start_agent(agents)
      assert_receive {:"$gen_cast", {:node_is_up, "node-a", _metadata}}, 3_000

      invalid = %{@job | parameters: []}
      assert {:error, {:command_send_failed, :invalid_command}} = TCPServer.send_command("node-a", invalid)
      assert :ok = TCPServer.send_command("node-a", @job)
    end

    test "delivers a stack of the largest size", %{agents: agents} do
      start_agent(agents)
      assert_receive {:"$gen_cast", {:node_is_up, "node-a", _metadata}}, 3_000

      job = stack_job(StackSpec.max_bytes())
      assert :ok = TCPServer.send_command("node-a", job)
      assert_receive {:command_accepted, %{"kind" => "stack_deploy", "args" => [spec]}}, 20_000
      assert StackSpec.total_bytes(spec["files"]) == StackSpec.max_bytes()
    end

    test "refuses a large stack for an older agent and keeps it connected", %{agents: agents} do
      start_agent(agents, protocols: [Exdock.TestSupport.OldWire], limits: [])
      assert_receive {:"$gen_cast", {:node_is_up, "node-a", _metadata}}, 3_000

      limit = 12 * 1024 * 1024
      assert {:error, :agent_outdated} = TCPServer.send_command("node-a", stack_job(limit + 1))
      assert :ok = TCPServer.send_command("node-a", stack_job(limit))
      assert_receive {:command_accepted, %{"kind" => "stack_deploy"}}, 10_000
    end
  end

  test "reports an unavailable server instead of exiting" do
    assert {:error, :server_unavailable} = TCPServer.send_command("node-a", @job, :missing_tcp_server)
  end

  defp stack_job(bytes) do
    spec = StackSpec.new("web", [StackSpec.file("compose.yaml", :binary.copy("x", bytes))])
    %Job{id: "stack-job", name: :stack_deploy, parameters: [Exdock.Sensitive.wrap(spec)]}
  end

  defp start_agent(agents, opts \\ []) do
    start_supervised!(
      {NodeWire.Client,
       protocols: Keyword.get(opts, :protocols, [Exdock.Wire.V1]),
       limits: Keyword.get(opts, :limits, Exdock.Wire.Limits.limits()),
       handler: Exdock.TestSupport.NativeAgent,
       handler_args: self(),
       phases: Exdock.Wire.Phases.client(),
       reconnect: [enabled: false],
       transport: {:tls, [host: "localhost", port: NodeWire.Server.port(agents), options: [verify: :verify_none]]}}
    )
  end
end
