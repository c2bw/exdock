defmodule Exdock.Metrics.Store do
  @moduledoc """
  Owns the metrics database.

  The database is opened when there is something in it or something to write, so
  nothing is created while the setting is off. A directory that cannot be opened
  never keeps Exdock from starting: it is tried again with the next points, and
  the points in between are lost.

  Queries go to the database directly, see `Exdock.Metrics.History`.
  """

  use GenServer
  require Logger

  alias Exdock.Metrics

  @database Exdock.Metrics.Database
  @write_timeout 15_000
  # Rounds that may wait for a slow disk before new ones are dropped.
  @max_waiting 100

  defstruct [:path, :database, :monitor, failing?: false]

  @type option :: {:path, Path.t()} | {:name, GenServer.name()}

  @spec start_link([option()]) :: GenServer.on_start()
  def start_link(opts), do: GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))

  def child_spec(opts), do: %{id: __MODULE__, start: {__MODULE__, :start_link, [opts]}, shutdown: 30_000}

  @doc "The name of the open database, for queries."
  @spec database() :: atom()
  def database, do: @database

  @doc "Stores points in the background."
  @spec write([Metrics.Sample.point()], GenServer.server()) :: :ok
  def write(points, server \\ __MODULE__) when is_list(points), do: GenServer.cast(server, {:write, points})

  @impl true
  def init(opts) do
    Process.flag(:trap_exit, true)
    {:ok, %__MODULE__{path: Keyword.fetch!(opts, :path)}, {:continue, :open_existing}}
  end

  # Old points also expire while the setting is off.
  @impl true
  def handle_continue(:open_existing, state) do
    if File.exists?(Path.join(state.path, "VERSION")), do: {:noreply, open(state)}, else: {:noreply, state}
  end

  @impl true
  def handle_cast({:write, points}, state) do
    {:message_queue_len, waiting} = Process.info(self(), :message_queue_len)

    if waiting > @max_waiting,
      do: {:noreply, failed(state, :disk_too_slow)},
      else: {:noreply, state |> open() |> store(points)}
  end

  @impl true
  def handle_info({:DOWN, monitor, :process, _pid, reason}, %{monitor: monitor} = state),
    do: {:noreply, failed(%{state | database: nil, monitor: nil}, reason)}

  def handle_info(_message, state), do: {:noreply, state}

  @impl true
  def terminate(_reason, %{database: nil}), do: :ok
  def terminate(_reason, %{database: database}), do: TempoDB.close(database)

  defp open(%{database: nil} = state) do
    # Left over when this process was killed
    if pid = GenServer.whereis(@database), do: TempoDB.close(pid)

    case TempoDB.open(state.path, name: @database, retention: {:days, Metrics.retention_days()}) do
      {:ok, database} -> %{state | database: database, monitor: Process.monitor(database)}
      {:error, reason} -> failed(state, reason)
    end
  end

  defp open(state), do: state

  defp store(%{database: nil} = state, _points), do: state

  defp store(state, points) do
    case TempoDB.write_batch(state.database, points, timeout: @write_timeout) do
      :ok -> recovered(state)
      {:error, reason} -> failed(state, reason)
    end
  end

  # One line when it starts and one when it ends, not one every few seconds.
  defp failed(%{failing?: true} = state, _reason), do: state

  defp failed(state, reason) do
    Logger.error("Container metrics cannot be stored in #{state.path}: #{inspect(reason)}")
    %{state | failing?: true}
  end

  defp recovered(%{failing?: false} = state), do: state

  defp recovered(state) do
    Logger.info("Container metrics are stored again")
    %{state | failing?: false}
  end
end
