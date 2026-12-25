defmodule Exdock.ClientLib.StatsCollector do
  @moduledoc """
  Sends statistics of all running containers at a fixed interval, while the server
  asks for it.

  A round that takes longer than the interval is never joined by a second one.
  """

  use GenServer
  require Logger

  alias Exdock.ClientLib.Jobs.Context
  alias Exdock.ClientLib.Utils
  alias Exdock.Protocol.Message, as: ProtocolMessage

  @task_supervisor Exdock.Client.Connection.TaskSupervisor

  defstruct [:node, :owner, :context, interval: nil, timer: nil, round: nil, failing?: false]

  def start_link(args, opts \\ []),
    do: GenServer.start_link(__MODULE__, args, Keyword.put_new(opts, :name, __MODULE__))

  @spec configure(map(), GenServer.server()) :: :ok
  def configure(%{"enabled" => _, "interval_seconds" => _} = settings, server \\ __MODULE__),
    do: GenServer.cast(server, {:configure, settings})

  @impl true
  def init({node, owner, context}),
    do: {:ok, %__MODULE__{node: node, owner: owner, context: context}, {:continue, :restore}}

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

  defp apply_settings(state, %{"enabled" => true, "interval_seconds" => seconds}) do
    interval = seconds * 1_000
    if interval == state.interval, do: state, else: tick(%{stop(state) | interval: interval})
  end

  defp apply_settings(state, %{"enabled" => false}), do: stop(state)

  @impl true
  def handle_info({:timeout, timer, :tick}, %{timer: timer} = state), do: {:noreply, tick(state)}

  def handle_info({ref, result}, %{round: %Task{ref: ref}} = state) do
    Process.demonitor(ref, [:flush])
    {:noreply, finish(%{state | round: nil}, result)}
  end

  def handle_info({:DOWN, ref, :process, _pid, reason}, %{round: %Task{ref: ref}} = state),
    do: {:noreply, finish(%{state | round: nil}, {:error, reason})}

  # Timers and rounds that were stopped in the meantime
  def handle_info(_message, state), do: {:noreply, state}

  defp tick(state) do
    state = %{state | timer: :erlang.start_timer(state.interval, self(), :tick)}
    if state.round, do: state, else: %{state | round: start_round(state.context)}
  end

  defp start_round(context) do
    Task.Supervisor.async_nolink(@task_supervisor, fn ->
      {engine, conn} = Context.connect(context)
      engine.container_stats(conn)
    end)
  end

  defp stop(state) do
    if state.timer, do: :erlang.cancel_timer(state.timer)
    if state.round, do: Task.shutdown(state.round, :brutal_kill)
    %{state | interval: nil, timer: nil, round: nil, failing?: false}
  end

  defp finish(state, {:ok, samples}) do
    if samples != [] do
      message = ProtocolMessage.container_stats(state.node, samples)
      GenServer.cast(state.owner, {:client_message, {:container_stats, message}})
    end

    %{state | failing?: false}
  end

  defp finish(%{failing?: true} = state, {:error, _reason}), do: state

  defp finish(state, {:error, reason}) do
    Logger.warning("Reading container statistics failed, trying again: #{Utils.error_message(reason)}")
    %{state | failing?: true}
  end
end
