defmodule Exdock.Metrics.History do
  @moduledoc """
  Reads the metrics of one container for charts.

  TempoDB selects the few hundred points that matter for the shape of a chart, so
  most points never leave the database. The average and the peak of a gauge still
  come from all points. Counters become rates between the selected points, which are
  exact averages for the time between them, and their peak is the highest of these.

  A container that was created again has a new ID and is a new series. One query selects
  the points of all of them, and their stretches are joined here.
  """

  alias Exdock.Metrics
  alias Exdock.Metrics.Store

  @hour 3_600
  @day 86_400

  @timeframes [
    %{id: "30m", label: "30 min", seconds: 1_800},
    %{id: "1h", label: "1 h", seconds: @hour},
    %{id: "3h", label: "3 h", seconds: 3 * @hour},
    %{id: "6h", label: "6 h", seconds: 6 * @hour},
    %{id: "12h", label: "12 h", seconds: 12 * @hour},
    %{id: "24h", label: "24 h", seconds: @day},
    %{id: "3d", label: "3 days", seconds: 3 * @day},
    %{id: "7d", label: "7 days", seconds: 7 * @day},
    %{id: "14d", label: "14 days", seconds: 14 * @day},
    %{id: "30d", label: "30 days", seconds: 30 * @day}
  ]

  # Points of a chart, about one for each pixel of its width
  @resolution 400

  # Queries at the same time, when one cannot read all points
  @concurrency 4

  @type timeframe :: %{id: String.t(), label: String.t(), seconds: pos_integer()}

  @typedoc "Time in Unix microseconds and the value, or the rate since the point before."
  @type point :: {integer(), number()}

  @typedoc """
  `stretches` have a time without measurements between them. `sums` are the same for
  what a counter rose since the start, for fields where `Exdock.Metrics.summable?/1`.
  """
  @type series :: %{
          required(:stretches) => [[point()]],
          required(:average) => number() | nil,
          required(:peak) => number() | nil,
          optional(:sums) => [[point()]]
        }

  @type t :: %{from: DateTime.t(), to: DateTime.t(), series: %{String.t() => series()}, database_us: non_neg_integer()}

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
  def fetch(node, container, %{seconds: seconds}, now \\ DateTime.utc_now(), database \\ Store.database()) do
    from = DateTime.add(now, -seconds, :second)
    tags = %{"node" => node, "container" => container}
    step_us = div(seconds * 1_000_000, @resolution)
    max_gap_us = 3 * max(step_us, Metrics.interval_seconds() * 1_000_000)
    options = [range: {from, now}, tags: tags]

    {database_us, result} = :timer.tc(fn -> read(database, options, max_gap_us) end)

    with {:ok, totals, selected} <- result do
      series =
        for {fields, segments} <- selected, field <- fields, into: %{} do
          {field.name, series(field, segments, totals, step_us, max_gap_us)}
        end

      {:ok, %{from: from, to: now, series: series, database_us: database_us}}
    end
  end

  # Returns the selected points of each group of fields, in order of time. The totals are another query beside it.
  defp read(database, options, max_gap_us) do
    totals = Task.async(fn -> totals(database, options) end)
    selected = select(database, options, max_gap_us, groups())

    with {:ok, totals} <- Task.await(totals, :infinity),
         {:ok, charts} <- selected do
      {:ok, totals, Enum.map(groups(), &{&1, in_order(&1, charts)})}
    end
  end

  # A chart has the fields of one group, or those of them that were ever measured.
  defp in_order(fields, charts) do
    names = names(fields)

    for(%{select: [name | _], segments: segments} <- charts, name in names, segment <- segments, segment != [], do: segment)
    |> Enum.sort_by(fn [first | _] -> first.timestamp end, DateTime)
  end

  # One query finds the points of all container IDs for all groups, which takes most of the time. Too many
  # points for the limit of one query are read group by group.
  defp select(database, options, max_gap_us, groups) do
    case query(database, options, max_gap_us, Enum.map(groups, &names/1)) do
      {:error, {:result_too_large, _}} when length(groups) > 1 -> select_apart(database, options, max_gap_us, groups)
      result -> result
    end
  end

  defp select_apart(database, options, max_gap_us, groups) do
    groups
    |> Task.async_stream(&select(database, options, max_gap_us, [&1]), max_concurrency: @concurrency, timeout: :infinity)
    |> Enum.reduce_while({:ok, []}, fn
      {:ok, {:ok, charts}}, {:ok, found} -> {:cont, {:ok, charts ++ found}}
      {:ok, error}, _found -> {:halt, error}
    end)
  end

  defp query(_database, _options, _max_gap_us, []), do: {:ok, []}

  defp query(database, options, max_gap_us, selections) do
    options =
      options ++
        [
          group_by: ["container_id"],
          select: selections,
          downsample: :multivariate,
          resolution: {:points, @resolution},
          max_gap: {:milliseconds, div(max_gap_us, 1_000)},
          segments: true
        ]

    case TempoDB.query(database, Metrics.measurement(), options) do
      # No container ever had this field. The database says so before it reads anything.
      {:error, {:unknown_column, %{kind: :field, name: name}}} ->
        query(database, Keyword.take(options, [:range, :tags]), max_gap_us, without(selections, name))

      # Nothing was ever stored
      {:error, :unknown_measurement} ->
        {:ok, []}

      result ->
        result
    end
  end

  defp without(selections, name), do: selections |> Enum.map(&List.delete(&1, name)) |> Enum.reject(&(&1 == []))

  defp names(fields), do: Enum.map(fields, & &1.name)

  defp totals(database, options) do
    options = options ++ [aggregate: [:count, :mean, :max], group_by: ["container_id"]]

    case TempoDB.query(database, Metrics.measurement(), options) do
      # Nothing was ever stored
      {:error, :unknown_measurement} -> {:ok, []}
      result -> result
    end
  end

  # A point that lacks a field is skipped for all fields of its group. These come and go together.
  defp groups, do: Metrics.fields() |> Enum.group_by(& &1.group) |> Map.values()

  defp series(field, segments, totals, step_us, max_gap_us) do
    measured =
      for points <- segments do
        for point <- points, value = point.fields[field.name], do: {DateTime.to_unix(point.timestamp, :microsecond), value}
      end

    {summary, points} =
      case field.kind do
        :gauge ->
          {gauge_summary(field.name, totals), measured}

        :counter ->
          rates = Enum.map(measured, &rates(&1, step_us))

          {counter_summary(Enum.concat(rates)),
           for(points <- rates, do: for({time, rate, _duration} <- points, do: {time, rate}))}
      end

    stretches = points |> Enum.reject(&(&1 == [])) |> join(max_gap_us)
    series = Map.put(summary, :stretches, stretches)
    if Metrics.summable?(field), do: Map.put(series, :sums, sums(segments, field.name, max_gap_us)), else: series
  end

  # Unlike a rate, a sum goes on where measurements were missing: Docker kept counting.
  defp sums(segments, name, max_gap_us) do
    {sums, _sum} =
      segments
      |> rises(name)
      |> join(max_gap_us)
      |> Enum.map_reduce(0, fn points, sum ->
        Enum.map_reduce(points, sum, fn {time, rise}, sum -> {{time, sum + rise}, sum + rise} end)
      end)

    sums
  end

  # `last` has the last value of each container ID, as an old container can come back.
  defp rises(segments, name) do
    {rises, _last} =
      Enum.map_reduce(segments, %{}, fn points, last ->
        points = for point <- points, value = point.fields[name], do: {point, value}

        Enum.map_reduce(points, last, fn {point, value}, last ->
          id = point.tags["container_id"]
          {{DateTime.to_unix(point.timestamp, :microsecond), since_last(last, id, value)}, Map.put(last, id, value)}
        end)
      end)

    Enum.reject(rises, &(&1 == []))
  end

  # What the first container counted before the start is not part of the sum. Later
  # ones were created since then, so all that they counted is.
  defp since_last(last, _id, _value) when last == %{}, do: 0
  defp since_last(last, id, value), do: rise(Map.get(last, id, 0), value)

  # A selection has points that are close to each other and points that are not. Every
  # rate covers at least a step, so that short ones do not look like peaks. It comes
  # with the microseconds that it covers, as its neighbors do not tell after a gap.
  defp rates([], _step_us), do: []

  defp rates([{time, value} | points], step_us) do
    {rates, since, last, _value, rise} =
      Enum.reduce(points, {[], time, time, value, 0}, fn {time, value}, {rates, since, _last, before, rise} ->
        rise = rise + rise(before, value)

        if time - since >= step_us,
          do: {[{time, per_second(rise, time - since), time - since} | rates], time, time, value, 0},
          else: {rates, since, time, value, rise}
      end)

    # Shorter than a step as a whole
    if rates == [] and last > since, do: [{last, per_second(rise, last - since), last - since}], else: Enum.reverse(rates)
  end

  # Below the previous value: the container was restarted and counts from zero.
  defp rise(before, value) when value >= before, do: value - before
  defp rise(_before, value), do: value

  defp per_second(rise, microseconds), do: rise * 1_000_000 / microseconds

  # A container that was created again continues the line.
  defp join([], _max_gap_us), do: []

  defp join([first | stretches], max_gap_us) do
    stretches
    |> Enum.reduce([first], fn [{start, _} | _] = stretch, [last | joined] ->
      {stop, _} = List.last(last)

      cond do
        # An old container came back, and its points are on both sides of the other's.
        start < stop -> [Enum.sort(last ++ stretch) | joined]
        start - stop <= max_gap_us -> [last ++ stretch | joined]
        true -> [stretch, last | joined]
      end
    end)
    |> Enum.reverse()
  end

  defp gauge_summary(name, totals) do
    case for(%{values: %{^name => %{count: count} = value}} <- totals, count > 0, do: value) do
      [] -> %{average: nil, peak: nil}
      values -> %{average: weighted(Enum.map(values, &{&1.mean, &1.count})), peak: values |> Enum.map(& &1.max) |> Enum.max()}
    end
  end

  defp counter_summary([]), do: %{average: nil, peak: nil}

  defp counter_summary(rates) do
    %{
      average: weighted(for {_time, rate, duration} <- rates, do: {rate, duration}),
      peak: rates |> Enum.map(&elem(&1, 1)) |> Enum.max()
    }
  end

  defp weighted(values) do
    {sum, weight} = Enum.reduce(values, {0, 0}, fn {value, weight}, {sum, total} -> {sum + value * weight, total + weight} end)
    sum / weight
  end
end
