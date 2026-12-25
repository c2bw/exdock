defmodule Exdock.Metrics.History do
  @moduledoc """
  Reads the metrics of one container for charts.

  All points of the timeframe are read, a few days at a time, and combined into at
  most a few hundred buckets. Counters become rates between neighboring points, so
  a restart or a pause in the measurements never looks like a peak.
  """

  alias Exdock.Metrics
  alias Exdock.Metrics.History.Fold
  alias Exdock.Metrics.Store

  @minute 60
  @hour 3_600
  @day 86_400

  # A bucket of nil keeps every point.
  @timeframes [
    %{id: "30m", label: "30 min", seconds: 30 * @minute, bucket: nil},
    %{id: "1h", label: "1 h", seconds: @hour, bucket: nil},
    %{id: "3h", label: "3 h", seconds: 3 * @hour, bucket: 30},
    %{id: "6h", label: "6 h", seconds: 6 * @hour, bucket: @minute},
    %{id: "12h", label: "12 h", seconds: 12 * @hour, bucket: 2 * @minute},
    %{id: "24h", label: "24 h", seconds: @day, bucket: 5 * @minute},
    %{id: "3d", label: "3 days", seconds: 3 * @day, bucket: 15 * @minute},
    %{id: "7d", label: "7 days", seconds: 7 * @day, bucket: 30 * @minute},
    %{id: "14d", label: "14 days", seconds: 14 * @day, bucket: @hour},
    %{id: "30d", label: "30 days", seconds: 30 * @day, bucket: 2 * @hour}
  ]

  # Bounds the memory of a request: 69,120 points of a container at the shortest interval,
  # while TempoDB returns at most 100,000.
  @chunk_us 4 * @day * 1_000_000

  @type timeframe :: %{id: String.t(), label: String.t(), seconds: pos_integer(), bucket: pos_integer() | nil}

  @typedoc "Time in Unix microseconds, the average, and the highest value."
  @type point :: {integer(), number(), number()}

  @type t :: %{
          from: DateTime.t(),
          to: DateTime.t(),
          step_us: pos_integer(),
          series: %{String.t() => [point()]},
          database_us: non_neg_integer()
        }

  @doc "The timeframes up to the first one that covers everything that is kept."
  @spec timeframes(pos_integer()) :: [timeframe()]
  def timeframes(retention_days \\ Metrics.retention_days()) do
    {shorter, covering} = Enum.split_while(@timeframes, &(&1.seconds < retention_days * @day))
    shorter ++ Enum.take(covering, 1)
  end

  @spec timeframe(String.t()) :: {:ok, timeframe()} | :error
  def timeframe(id) do
    case Enum.find(@timeframes, &(&1.id == id)) do
      nil -> :error
      timeframe -> {:ok, timeframe}
    end
  end

  @doc "`database_us` is the time that the database took, without the work on its answers."
  @spec fetch(String.t(), String.t(), timeframe(), DateTime.t(), TempoDB.db()) :: {:ok, t()} | {:error, term()}
  def fetch(node, container, %{seconds: seconds, bucket: bucket}, now \\ DateTime.utc_now(), database \\ Store.database()) do
    to = DateTime.to_unix(now, :microsecond)
    from = to - seconds * 1_000_000
    bucket_us = bucket && bucket * 1_000_000
    start = if bucket_us, do: from - Integer.mod(from, bucket_us), else: from
    tags = %{"node" => node, "container" => container}

    with {:ok, folds, database_us} <- read(database, tags, start, to, bucket_us) do
      {:ok,
       %{
         from: DateTime.from_unix!(from, :microsecond),
         to: now,
         step_us: max(bucket_us || 0, Metrics.interval_seconds() * 1_000_000),
         series: Map.new(folds, fn {name, fold} -> {name, fold |> close_bucket() |> Map.fetch!(:points) |> Enum.reverse()} end),
         database_us: database_us
       }}
    end
  end

  defp read(database, tags, from, to, bucket_us) do
    folds = Map.new(Metrics.fields(), &{&1.name, %Fold{kind: &1.kind, bucket_us: bucket_us}})

    from
    |> Stream.iterate(&(&1 + @chunk_us))
    |> Stream.take_while(&(&1 < to))
    |> Enum.reduce_while({:ok, folds, 0}, fn start, {:ok, folds, total} ->
      range = {start, min(start + @chunk_us, to)}
      {elapsed, result} = :timer.tc(fn -> TempoDB.columns(database, Metrics.measurement(), range: range, tags: tags) end)

      case result do
        {:ok, columns} -> {:cont, {:ok, fold(folds, columns), total + elapsed}}
        # Nothing was ever stored
        {:error, :unknown_measurement} -> {:halt, {:ok, folds, total + elapsed}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  defp fold(folds, %{timestamps: times, tags: tags, fields: fields}) do
    Map.new(folds, fn {name, fold} ->
      case fields do
        %{^name => values} -> {name, add(times, tags["container_id"], values, fold)}
        _never_measured -> {name, fold}
      end
    end)
  end

  defp add([], [], [], fold), do: fold
  defp add([_ | times], [_ | ids], [nil | values], fold), do: add(times, ids, values, fold)

  defp add([time | times], [_ | ids], [value | values], %{kind: :gauge} = fold),
    do: add(times, ids, values, measured(fold, time, value, 1))

  defp add([time | times], [id | ids], [value | values], %{kind: :counter, previous: previous} = fold) do
    fold =
      case previous do
        {before, ^id, old} when time > before -> measured(fold, time, rise(old, value), (time - before) / 1_000_000)
        _another_container -> fold
      end

    add(times, ids, values, %{fold | previous: {time, id, value}})
  end

  # Below the previous value: the container was restarted and counts from zero.
  defp rise(old, value) when value >= old, do: value - old
  defp rise(_old, value), do: value

  defp measured(%{bucket_us: size} = fold, time, amount, weight) do
    bucket = if size, do: div(time, size), else: time
    fold = if bucket == fold.bucket, do: fold, else: %{close_bucket(fold) | bucket: bucket}

    %{
      fold
      | count: fold.count + 1,
        times: fold.times + time,
        amount: fold.amount + amount,
        weight: fold.weight + weight,
        peak: max(fold.peak, amount / weight)
    }
  end

  defp close_bucket(%{count: 0} = fold), do: fold

  defp close_bucket(fold) do
    point = {div(fold.times, fold.count), fold.amount / fold.weight, fold.peak}
    %{fold | points: [point | fold.points], count: 0, times: 0, amount: 0, weight: 0, peak: 0}
  end
end
