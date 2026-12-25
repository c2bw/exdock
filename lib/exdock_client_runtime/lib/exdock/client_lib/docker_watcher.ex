defmodule Exdock.ClientLib.DockerWatcher do
  @moduledoc """
  Reports changes on this node as they happen, while the server asks for it.

  One task reads Docker's event stream. Events that arrive close together are
  collected, then a second task inspects what changed. The server applies messages
  in the order they arrive, so an inspection never overlaps a node refresh: older
  facts could otherwise replace newer ones.
  """

  use GenServer
  require Logger

  alias Exdock.ClientLib.{CommandDispatcher, Utils}
  alias Exdock.ClientLib.Jobs.Context
  alias Exdock.Protocol.Message, as: ProtocolMessage

  @task_supervisor Exdock.Client.Connection.TaskSupervisor

  @timing %{
    # Collect events until Docker was quiet for this long, but no longer than max_wait.
    quiet: 500,
    max_wait: 2_000,
    busy_retry: 250,
    open_timeout: 30_000,
    min_backoff: 1_000,
    max_backoff: 30_000
  }

  defstruct [
    :node,
    :owner,
    :wire,
    :context,
    :dispatcher,
    :timing,
    enabled?: false,
    retrieve_resources: false,
    reader: nil,
    open_timer: nil,
    backoff: nil,
    live_since: nil,
    reported: nil,
    index: nil,
    pending: MapSet.new(),
    pending_since: nil,
    flush_timer: nil,
    inspection: nil
  ]

  def start_link(args, opts \\ []) do
    {timing, opts} = Keyword.pop(opts, :timing, %{})
    {dispatcher, opts} = Keyword.pop(opts, :dispatcher, CommandDispatcher)
    GenServer.start_link(__MODULE__, {args, dispatcher, timing}, Keyword.put_new(opts, :name, __MODULE__))
  end

  @spec configure(map(), GenServer.server()) :: :ok
  def configure(%{"enabled" => _, "retrieve_resources" => _} = settings, server \\ __MODULE__),
    do: GenServer.cast(server, {:configure, settings})

  @impl true
  def init({{node, owner, wire, context}, dispatcher, timing}) do
    timing = Map.merge(@timing, Map.new(timing))

    state = %__MODULE__{
      node: node,
      owner: owner,
      wire: wire,
      context: context,
      dispatcher: dispatcher,
      timing: timing,
      backoff: timing.min_backoff
    }

    {:ok, state, {:continue, :restore}}
  end

  # The server asks once per connection, so a restart after a crash has to
  # remember what was asked on this one.
  @impl true
  def handle_continue(:restore, %{owner: owner} = state) do
    case Application.get_env(:exdock_client, __MODULE__) do
      {^owner, settings} -> {:noreply, apply_settings(state, settings)}
      _other -> {:noreply, state}
    end
  end

  @impl true
  def handle_cast({:configure, settings}, state) do
    Application.put_env(:exdock_client, __MODULE__, {state.owner, settings})
    {:noreply, apply_settings(state, settings)}
  end

  defp apply_settings(state, %{"enabled" => enabled?, "retrieve_resources" => resources?}) do
    state = %{state | retrieve_resources: resources?}

    cond do
      enabled? and not state.enabled? ->
        open(%{state | enabled?: true, reported: nil, backoff: state.timing.min_backoff})

      state.enabled? and not enabled? ->
        close(%{state | enabled?: false})

      true ->
        state
    end
  end

  ## Event stream

  @impl true
  def handle_info(:open, %{enabled?: true, reader: nil} = state), do: {:noreply, open(state)}
  def handle_info(:open, state), do: {:noreply, state}

  def handle_info({:docker_stream, pid, :open}, %{reader: %Task{pid: pid}} = state) do
    cancel(state.open_timer)
    # The first inspection only lists. Changes are found by comparing with it.
    {:noreply, start_inspection(%{state | open_timer: nil})}
  end

  def handle_info({:docker_stream, pid, event}, %{reader: %Task{pid: pid}} = state) do
    pending = if match?({:container, _id}, event), do: MapSet.put(state.pending, elem(event, 1)), else: state.pending
    {:noreply, schedule_flush(%{state | pending: pending, pending_since: state.pending_since || now()})}
  end

  def handle_info({:docker_stream, _stale_reader, _event}, state), do: {:noreply, state}

  def handle_info({:timeout, timer, :open_timeout}, %{open_timer: timer} = state),
    do: {:noreply, stream_down(state, :open_timeout)}

  def handle_info({ref, {:error, reason}}, %{reader: %Task{ref: ref}} = state),
    do: {:noreply, stream_down(state, reason)}

  def handle_info({:DOWN, ref, :process, _pid, reason}, %{reader: %Task{ref: ref}} = state),
    do: {:noreply, stream_down(state, reason)}

  ## Inspection

  def handle_info({:timeout, timer, :flush}, %{flush_timer: timer} = state) do
    state = %{state | flush_timer: nil}
    if state.inspection, do: {:noreply, state}, else: {:noreply, start_inspection(state)}
  end

  def handle_info({ref, result}, %{inspection: %{task: %Task{ref: ref}} = inspection} = state) do
    Process.demonitor(ref, [:flush])
    {:noreply, finish_inspection(%{state | inspection: nil}, inspection, result)}
  end

  def handle_info({:DOWN, ref, :process, _pid, reason}, %{inspection: %{task: %Task{ref: ref}} = inspection} = state),
    do: {:noreply, finish_inspection(%{state | inspection: nil}, inspection, {:error, reason})}

  # Timers and tasks that were replaced in the meantime
  def handle_info(_message, state), do: {:noreply, state}

  defp open(state) do
    watcher = self()

    reader =
      Task.Supervisor.async_nolink(@task_supervisor, fn ->
        {engine, conn} = Context.connect(state.context)
        engine.stream_events(conn, watcher)
      end)

    %{state | reader: reader, open_timer: timer(state.timing.open_timeout, :open_timeout)}
  end

  defp close(state) do
    if state.reader, do: Task.shutdown(state.reader, :brutal_kill)
    if state.inspection, do: Task.shutdown(state.inspection.task, :brutal_kill)
    cancel(state.open_timer)
    cancel(state.flush_timer)

    %{
      state
      | reader: nil,
        open_timer: nil,
        live_since: nil,
        index: nil,
        pending: MapSet.new(),
        pending_since: nil,
        flush_timer: nil,
        inspection: nil
    }
  end

  defp stream_down(state, reason) do
    # A stream that lasted was healthy, so the next attempt may follow quickly.
    lasted? = state.live_since != nil and now() - state.live_since > state.timing.max_backoff
    backoff = if lasted?, do: state.timing.min_backoff, else: state.backoff
    log_down(state, reason)
    Process.send_after(self(), :open, backoff)

    state |> close() |> report("down") |> Map.put(:backoff, min(backoff * 2, state.timing.max_backoff))
  end

  defp log_down(%{reported: "down"}, _reason), do: :ok

  defp log_down(_state, reason),
    do: Logger.warning("Docker event stream ended, trying again: #{Utils.error_message(reason)}")

  defp schedule_flush(%{index: nil} = state), do: state
  defp schedule_flush(%{inspection: %{}} = state), do: state

  defp schedule_flush(state) do
    cancel(state.flush_timer)
    remaining = state.pending_since + state.timing.max_wait - now()
    %{state | flush_timer: timer(max(min(state.timing.quiet, remaining), 0), :flush)}
  end

  defp start_inspection(state) do
    case activity(state) do
      %{busy?: false, refreshes: refreshes} ->
        %{context: context, index: index, retrieve_resources: resources?} = state
        ids = if index, do: MapSet.to_list(state.pending), else: []

        task =
          Task.Supervisor.async_nolink(@task_supervisor, fn ->
            {engine, conn} = Context.connect(context)
            engine.inventory_changes(conn, ids, index, resources?)
          end)

        state = %{state | inspection: %{task: task, ids: ids, refreshes: refreshes}}
        if index, do: %{state | pending: MapSet.new(), pending_since: nil}, else: state

      _busy ->
        %{state | flush_timer: timer(state.timing.busy_retry, :flush)}
    end
  end

  # The first listing is only a starting point. The server answers "live" with a
  # full refresh, which covers everything that happened before it.
  defp finish_inspection(%{index: nil} = state, _inspection, {:ok, nil, index}) do
    state = report(%{state | index: index, live_since: now()}, "live")
    Logger.info("Following Docker events")
    if state.pending_since, do: schedule_flush(state), else: state
  end

  defp finish_inspection(%{index: nil} = state, _inspection, {:error, reason}), do: stream_down(state, reason)

  defp finish_inspection(state, inspection, {:ok, changes, index}) do
    if activity(state) == %{busy?: false, refreshes: inspection.refreshes} do
      publish(state, changes)
      state = %{state | index: index}
      if state.pending_since, do: schedule_flush(state), else: state
    else
      # A refresh started meanwhile and may have read Docker before or after this.
      retry(state, inspection, state.timing.busy_retry)
    end
  end

  defp finish_inspection(state, inspection, {:error, reason}) do
    Logger.warning("Reading changed containers failed, trying again: #{Utils.error_message(reason)}")
    retry(state, inspection, state.timing.min_backoff)
  end

  defp retry(state, inspection, delay) do
    pending = MapSet.union(state.pending, MapSet.new(inspection.ids))
    cancel(state.flush_timer)
    %{state | pending: pending, pending_since: state.pending_since || now(), flush_timer: timer(delay, :flush)}
  end

  defp publish(state, :resync), do: cast(state, ProtocolMessage.docker_change(state.node, "resync"))

  defp publish(_state, %{containers: [], images: [], removed_containers: [], removed_images: []}), do: :ok

  defp publish(state, changes) do
    encoded =
      state.wire.encode_result(
        "node_refresh",
        {%{ok: changes.containers, errored: []}, %{ok: changes.images, errored: []}}
      )

    payload = %{
      "containers" => encoded["containers"]["ok"],
      "images" => encoded["images"]["ok"],
      "removed_containers" => changes.removed_containers,
      "removed_images" => changes.removed_images
    }

    cast(state, ProtocolMessage.docker_change(state.node, "change", payload))
  end

  defp report(%{reported: status} = state, status), do: state

  defp report(state, status) do
    cast(state, ProtocolMessage.docker_change(state.node, status))
    %{state | reported: status}
  end

  defp cast(state, message), do: GenServer.cast(state.owner, {:client_message, {:docker_change, message}})

  defp activity(state) do
    CommandDispatcher.inventory_activity(state.dispatcher)
  catch
    # The dispatcher restarts on its own.
    :exit, _reason -> %{busy?: true, refreshes: 0}
  end

  defp timer(delay, message), do: :erlang.start_timer(delay, self(), message)
  defp cancel(nil), do: :ok
  defp cancel(timer), do: :erlang.cancel_timer(timer)
  defp now, do: System.monotonic_time(:millisecond)
end
