defmodule Exdock.Server.Connection.TCPServer do
  @moduledoc """
  Command-dispatch and readiness boundary for connected Exdock client nodes.

  NodeWire owns the connections. This server sends commands through it and tells
  the state owner when a node becomes ready or disconnects.
  """

  use GenServer

  require Logger

  alias Exdock.Protocol.StackSpec
  alias Exdock.Server.Connection.TCPServer.ClientLifecycle
  alias Exdock.Server.Jobs.Job

  @command_dispatch_timeout 7_000
  @command_send_timeout 5_000
  # The files of a stack can take a while on a slow network.
  @stack_jobs [:stack_deploy, :stack_preview]
  @stack_send_timeout Exdock.Wire.Limits.send_timeout_ms() + 5_000
  @stack_dispatch_timeout @stack_send_timeout + 2_000

  defstruct server: nil

  @type t :: %__MODULE__{server: GenServer.server()}

  @type command_error ::
          :server_unavailable
          | :node_not_connected
          | :agent_outdated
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
    {:ok, %__MODULE__{server: Keyword.fetch!(opts, :server)}}
  end

  @doc """
  Send one validated job command to a connected agent.

  Returns once the command was sent, which can take a minute for a job that
  `carries_stack?/1`. Returns `:agent_outdated` if the agent cannot receive a
  stack of this size.
  """
  @spec send_command(String.t(), Job.t(), GenServer.server()) :: :ok | {:error, command_error()}
  def send_command(node, %Job{} = job, server \\ __MODULE__) do
    timeout = if carries_stack?(job), do: @stack_dispatch_timeout, else: @command_dispatch_timeout
    call_tcp_server(server, {:send_command, node, job}, timeout)
  end

  @doc "Returns whether a job sends the files of a stack."
  @spec carries_stack?(Job.t()) :: boolean()
  def carries_stack?(%Job{name: name}), do: name in @stack_jobs

  @doc """
  Turns the live Docker updates of an agent on or off.

  Only agents that negotiated `events.v1` understand this message.
  """
  @spec watch_docker(String.t(), boolean(), GenServer.server()) :: :ok
  def watch_docker(node, enabled?, server \\ __MODULE__) when is_binary(node),
    do: GenServer.cast(server, {:watch_docker, node, enabled?})

  @doc """
  Turns the periodic container statistics of an agent on or off.

  Only agents that negotiated `stats.v1` understand this message.
  """
  @spec collect_stats(String.t(), boolean(), pos_integer(), GenServer.server()) :: :ok
  def collect_stats(node, enabled?, interval_seconds, server \\ __MODULE__) when is_binary(node),
    do: GenServer.cast(server, {:collect_stats, node, enabled?, interval_seconds})

  @spec connected_clients() :: %{String.t() => pid()}
  def connected_clients do
    call_tcp_server(__MODULE__, :connected_clients, @command_dispatch_timeout)
  end

  @impl true
  # A node that is slow to receive must not hold up the commands of other nodes.
  def handle_call({:send_command, node, %Job{} = job}, from, state) do
    {:ok, _pid} = Task.start(fn -> GenServer.reply(from, dispatch_command(state, node, job)) end)
    {:noreply, state}
  end

  def handle_call(:connected_clients, _, %{server: server} = state) do
    clients = NodeWire.Server.connections(server) |> Enum.filter(&(&1.phase == :ready)) |> Map.new(&{&1.identity, &1.owner})
    {:reply, clients, state}
  end

  @impl true
  def handle_cast({:watch_docker, node, enabled?}, state) do
    message = {:docker_events, Exdock.Protocol.Message.docker_events(enabled?)}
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
  # The connection handler stores what the agent reported in `conn.metadata`.
  def handle_info({:nodewire, :ready, conn, _}, s) do
    metadata =
      Map.merge(conn.metadata, %{
        "docker_events" => "events.v1" in conn.capabilities,
        "container_stats" => "stats.v1" in conn.capabilities
      })

    ClientLifecycle.ready(conn.identity, metadata)
    {:noreply, s}
  end

  # Also sent for every connection that is lost when a part of the NodeWire server fails.
  def handle_info({:nodewire, :disconnected, conn, reason}, s) do
    Logger.info("Agent [#{conn.identity}] disconnected: #{inspect(reason)}")
    ClientLifecycle.disconnected(conn.identity)
    {:noreply, s}
  end

  def handle_info({:nodewire, _, _, _}, s), do: {:noreply, s}

  defp dispatch_command(%{server: server}, node, %Job{} = job) do
    with {:ok, command} <- build_command(job),
         :ok <- check_agent(server, node, command),
         :ok <-
           NodeWire.Server.send(server, node, {:command, command},
             on_sent: {:track_job, tracked(job)},
             timeout_ms: send_timeout(job)
           ) do
      :ok
    else
      {:error, reason} ->
        Logger.error("Failed to send a command to [#{node}]: #{inspect(reason)}")
        {:error, command_error(reason)}
    end
  end

  defp command_error(:not_connected), do: :node_not_connected
  defp command_error(:agent_outdated), do: :agent_outdated
  defp command_error(reason), do: {:command_send_failed, reason}

  # NodeWire counts the tag against the same limit as the message, so the files must
  # not be in both. The connection only needs to recognize the result.
  defp tracked(job), do: if(carries_stack?(job), do: %{job | parameters: []}, else: job)

  defp send_timeout(job), do: if(carries_stack?(job), do: @stack_send_timeout, else: @command_send_timeout)

  # An older agent would close the connection instead of answering.
  defp check_agent(server, node, %{"args" => [%{"files" => _files} = spec]}) do
    with true <- StackSpec.large?(spec),
         {:ok, conn} <- NodeWire.Server.connection(server, node) do
      if "stacks.large.v1" in conn.capabilities, do: :ok, else: {:error, :agent_outdated}
    else
      false -> :ok
      :error -> {:error, :not_connected}
    end
  end

  defp check_agent(_server, _node, _command), do: :ok

  # A crash here would restart the connection tree and disconnect every agent, so
  # an invalid command only fails its own job. The arguments may hold secrets.
  defp build_command(%Job{} = job) do
    {:ok, Exdock.Protocol.Message.command(job.id, job.name, Exdock.Sensitive.unwrap_all(job.parameters))}
  rescue
    ArgumentError -> {:error, :invalid_command}
  end

  defp call_tcp_server(server, message, timeout) do
    GenServer.call(server, message, timeout)
  catch
    :exit, _reason -> {:error, :server_unavailable}
  end
end
