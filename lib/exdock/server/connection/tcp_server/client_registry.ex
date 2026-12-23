defmodule Exdock.Server.Connection.TCPServer.ClientRegistry do
  @moduledoc """
  Looks up the connection process of an agent by node name.

  NodeWire owns the registrations. This process only answers from them, under a
  stable name that the state owner can use.
  """

  use GenServer

  @type server :: GenServer.server()

  def start_link(opts), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @spec fetch(String.t(), server()) :: {:ok, pid()} | :error
  def fetch(client_name, server \\ __MODULE__), do: GenServer.call(server, {:fetch, client_name})

  @impl true
  def init(opts), do: {:ok, Keyword.fetch!(opts, :server)}

  @impl true
  def handle_call({:fetch, client_name}, _from, server) do
    reply =
      case NodeWire.Server.connection(server, client_name) do
        {:ok, connection} -> {:ok, connection.owner}
        :error -> :error
      end

    {:reply, reply, server}
  end
end
