defmodule Exdock.Server.Connection.SupervisorPortTest do
  use Exdock.DataCase, async: false
  use Exdock.Server.JobsCase

  alias Exdock.Server
  alias Exdock.Server.Connection
  alias Exdock.Server.Connection.SelfCert

  test "waits for a port that a stopped listener has not released yet" do
    start_supervised!({Server, email: "port@example.com", plain_password: "test-password-123"})
    # Generated up front, so that startup reaches the listener while the port is still held.
    {certificate, key} = SelfCert.generate()
    {:ok, socket} = :gen_tcp.listen(0, active: false, reuseaddr: true)
    {:ok, port} = :inet.port(socket)

    holder =
      spawn_link(fn ->
        receive do
          :release_later -> Process.send_after(self(), :release, 200)
        end

        receive do
          :release -> :gen_tcp.close(socket)
        end
      end)

    :ok = :gen_tcp.controlling_process(socket, holder)
    send(holder, :release_later)

    start_supervised!({Connection.Supervisor, {"port-auth", port, tls_options: [cert: certificate, key: key]}})
    assert NodeWire.Server.port(Exdock.AgentServer) == port
  end
end
