defmodule Exdock.Server.Connection.Supervisor do
  @moduledoc "Supervises the native NodeWire transport and Exdock domain boundary."
  use Supervisor
  alias Exdock.Server.Connection.{SelfCert, TCPServer}

  @port_release_attempts 50
  @port_release_interval_ms 20

  def start_link(args), do: Supervisor.start_link(__MODULE__, args, name: __MODULE__)
  def init({key, port}), do: init({key, port, []})

  def init({key, port, opts}) do
    tls =
      Keyword.get_lazy(opts, :tls_options, fn -> Application.get_env(:exdock, :agent_tls_options) || generated_tls_options() end)

    server_options = [
      name: Exdock.AgentServer,
      protocols: [Exdock.Wire.V1],
      handler: Exdock.Server.Connection.Native.Handler,
      handler_args: %{token: :crypto.hash(:sha256, key) |> Base.encode16()},
      transport: {:tls, [port: port, options: tls]},
      phases: Exdock.Wire.Phases.server(),
      handshake: [required_capabilities: ["jobs.v1"]],
      readiness_timeout_ms: 35_000,
      limits: Exdock.Wire.Limits.limits(),
      send_timeout_ms: Exdock.Wire.Limits.send_timeout_ms(),
      lifecycle_observer: TCPServer
    ]

    children = [
      {TCPServer, name: TCPServer, server: Exdock.AgentServer, reset_connections: true},
      server_child_spec(server_options),
      {TCPServer.ClientRegistry, server: Exdock.AgentServer}
    ]

    Supervisor.init(children, strategy: :one_for_all)
  end

  defp server_child_spec(options) do
    %{start: {module, function, args}} = spec = NodeWire.Server.child_spec(options)
    %{spec | start: {__MODULE__, :start_server, [{module, function, args}, @port_release_attempts]}}
  end

  # The operating system may release the port shortly after the previous listener has
  # died. Restarting at once can then fail often enough to exhaust this supervisor's
  # restart limit, so wait for the port here. Other listener errors surface after the
  # last attempt.
  @doc false
  def start_server({module, function, args} = start, attempts) do
    case apply(module, function, args) do
      {:error, {:shutdown, {:failed_to_start_child, NodeWire.Server.Listener, _reason}}} when attempts > 1 ->
        Process.sleep(@port_release_interval_ms)
        start_server(start, attempts - 1)

      result ->
        result
    end
  end

  defp generated_tls_options do
    {certificate, key} = SelfCert.generate()
    [cert: certificate, key: key, secure_renegotiate: true]
  end
end
