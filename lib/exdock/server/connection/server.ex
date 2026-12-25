defmodule Exdock.Server.Connection.TCPServer do
  @moduledoc """
  Command-dispatch and readiness boundary for connected Exdock client nodes.

  NodeWire owns the connections. This server sends commands through it and tells
  the state owner when a node becomes ready or disconnects.
  """

  use GenServer

  require Logger

  alias Exdock.Server.Connection.TCPServer.ClientLifecycle
  alias Exdock.Server.Jobs.Job

  @command_dispatch_timeout 7_000

  defstruct server: nil, native_metadata: %{}, native_ready: %{}, registry_monitor: nil

  @type t :: %__MODULE__{server: GenServer.server()}

  @type command_error ::
          :server_unavailable
          | :node_not_connected
          | {:command_send_failed, term()}

  def start_link(opts) when is_list(opts) do
    name = Keyword.get(opts, :name, __MODULE__)
    GenServer.start_link(__MODULE__, opts, name: name)
  end

  @impl true
  def init(opts) do
    # This child starts after all old connections have been shut down during a
    # connection-tree restart, and before new agents can become ready.
    if Keyword.get(opts, :reset_connections, false), do: ClientLifecycle.reset()
    send(self(), :watch_native_registry)
    {:ok, %__MODULE__{server: Keyword.fetch!(opts, :server)}}
  end

  @doc """
  Send one validated job command to a connected agent.
  """
  @spec send_command(String.t(), Job.t(), GenServer.server()) :: :ok | {:error, command_error()}
  def send_command(node, %Job{} = job, server \\ __MODULE__) do
    call_tcp_server(server, {:send_command, node, job})
  end

  @doc """
  Turns the live Docker updates of an agent on or off.

  Only agents that negotiated `events.v1` understand this message.
  """
  @spec watch_docker(String.t(), boolean(), boolean(), GenServer.server()) :: :ok
  def watch_docker(node, enabled?, retrieve_resources?, server \\ __MODULE__) when is_binary(node),
    do: GenServer.cast(server, {:watch_docker, node, enabled?, retrieve_resources?})

  @doc """
  Turns the periodic container statistics of an agent on or off.

  Only agents that negotiated `stats.v1` understand this message.
  """
  @spec collect_stats(String.t(), boolean(), pos_integer(), GenServer.server()) :: :ok
  def collect_stats(node, enabled?, interval_seconds, server \\ __MODULE__) when is_binary(node),
    do: GenServer.cast(server, {:collect_stats, node, enabled?, interval_seconds})

  @spec connected_clients() :: %{String.t() => pid()}
  def connected_clients do
    call_tcp_server(__MODULE__, :connected_clients)
  end

  @impl true
  def handle_call({:send_command, node, %Job{} = job}, _from, state) do
    case dispatch_command(state, node, job) do
      :ok ->
        {:reply, :ok, state}

      {:error, reason} = error ->
        Logger.error("Failed to send a command to [#{node}]: #{inspect(reason)}")
        {:reply, error, state}
    end
  end

  def handle_call(:connected_clients, _, %{server: server} = state) do
    clients = NodeWire.Server.connections(server) |> Enum.filter(&(&1.phase == :ready)) |> Map.new(&{&1.identity, &1.owner})
    {:reply, clients, state}
  end

  @impl true
  def handle_cast({:watch_docker, node, enabled?, retrieve_resources?}, state) do
    message = {:docker_events, Exdock.Protocol.Message.docker_events(enabled?, retrieve_resources?)}
    send_setting(state, node, message, "live Docker updates")
  end

  def handle_cast({:collect_stats, node, enabled?, interval_seconds}, state) do
    message = {:collect_stats, Exdock.Protocol.Message.collect_stats(enabled?, interval_seconds)}
    send_setting(state, node, message, "container statistics")
  end

  # A disconnected agent is asked again when it returns.
  defp send_setting(%{server: server} = state, node, message, label) do
    with {:error, reason} when reason != :not_connected <- NodeWire.Server.send(server, node, message) do
      Logger.error("Failed to change the #{label} of [#{node}]: #{inspect(reason)}")
    end

    {:noreply, state}
  end

  @impl true
  def handle_info(:watch_native_registry, %{server: server} = s) do
    registry =
      try do
        NodeWire.Server.child(server, NodeWire.Server.Registry)
      catch
        :exit, _ -> nil
      end

    if is_pid(registry) do
      {:noreply, %{s | registry_monitor: Process.monitor(registry)}}
    else
      Process.send_after(self(), :watch_native_registry, 20)
      {:noreply, s}
    end
  end

  def handle_info({:DOWN, ref, :process, _, _}, %{registry_monitor: ref} = s) do
    ClientLifecycle.reset()
    send(self(), :watch_native_registry)
    {:noreply, %{s | registry_monitor: nil, native_metadata: %{}, native_ready: %{}}}
  end

  def handle_info({:native_metadata, id, metadata}, s),
    do: {:noreply, native_ready(%{s | native_metadata: Map.put(s.native_metadata, id, metadata)}, id)}

  def handle_info({:nodewire, :ready, conn, _}, s),
    do: {:noreply, native_ready(%{s | native_ready: Map.put(s.native_ready, conn.id, conn)}, conn.id)}

  def handle_info({:nodewire, :disconnected, conn, reason}, s) do
    Logger.info("Agent [#{conn.identity}] disconnected: #{inspect(reason)}")
    ClientLifecycle.disconnected(conn.identity)
    {:noreply, %{s | native_metadata: Map.delete(s.native_metadata, conn.id), native_ready: Map.delete(s.native_ready, conn.id)}}
  end

  def handle_info({:nodewire, _, _, _}, s), do: {:noreply, s}

  defp native_ready(s, id) do
    with {:ok, conn} <- Map.fetch(s.native_ready, id), {:ok, metadata} <- Map.fetch(s.native_metadata, id) do
      metadata =
        Map.merge(metadata, %{
          "docker_events" => "events.v1" in conn.capabilities,
          "container_stats" => "stats.v1" in conn.capabilities
        })

      ClientLifecycle.ready(conn.identity, metadata)
      %{s | native_metadata: Map.delete(s.native_metadata, id), native_ready: Map.delete(s.native_ready, id)}
    else
      _ -> s
    end
  end

  defp dispatch_command(%{server: server}, node, %Job{} = job) do
    with {:ok, command} <- build_command(job),
         :ok <- NodeWire.Server.send(server, node, {:command, command}, on_sent: {:track_job, job}) do
      :ok
    else
      {:error, :not_connected} -> {:error, :node_not_connected}
      {:error, reason} -> {:error, {:command_send_failed, reason}}
    end
  end

  # A crash here would restart the connection tree and disconnect every agent, so
  # an invalid command only fails its own job. The arguments may hold secrets.
  defp build_command(%Job{} = job) do
    {:ok, Exdock.Protocol.Message.command(job.id, job.name, Exdock.Sensitive.unwrap_all(job.parameters))}
  rescue
    ArgumentError -> {:error, :invalid_command}
  end

  defp call_tcp_server(server, message) do
    GenServer.call(server, message, @command_dispatch_timeout)
  catch
    :exit, _reason -> {:error, :server_unavailable}
  end
end
