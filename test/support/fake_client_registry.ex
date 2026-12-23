defmodule Exdock.TestSupport.FakeClientRegistry do
  @moduledoc "Answers `ClientRegistry` lookups from a map of node names and connection processes."
  use GenServer

  def start_link(clients), do: GenServer.start_link(__MODULE__, clients, name: Exdock.Server.Connection.TCPServer.ClientRegistry)

  def put(server, client_name, handler), do: GenServer.call(server, {:put, client_name, handler})

  @impl true
  def init(clients), do: {:ok, clients}

  @impl true
  def handle_call({:fetch, client_name}, _from, clients), do: {:reply, Map.fetch(clients, client_name), clients}
  def handle_call({:put, client_name, handler}, _from, clients), do: {:reply, :ok, Map.put(clients, client_name, handler)}
end
