defmodule Exdock.Metrics.History do
  @moduledoc """
  Reads the metrics of one container for charts.

  TempoDB selects the few hundred points that matter for the shape of a chart, so
  most points never leave the database. The average and the peak of a gauge still
  come from all points. Counters become rates between the selected points, which are
  exact averages for the time between them, and their peak is the highest of these.

  TempoDB downsamples one series at a time. A container that was created again has a
  new ID and is a new series, and the stretches of all of them are joined here.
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

  # Queries at the same time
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

  # Returns the selected points of each group of fields, in order of time.
  defp read(database, options, max_gap_us) do
    with {:ok, totals} <- totals(database, options),
         {:ok, found} <- totals |> queries() |> run(database, options, max_gap_us) do
      {:ok, totals, Enum.map(groups(), &{&1, in_order(for {fields, segments} <- found, fields == &1, do: segments)})}
    end
  end

  defp in_order(found), do: found |> Enum.concat() |> Enum.sort_by(fn [first | _] -> first.timestamp end, DateTime)

  # Every container ID gets a part of the resolution, by its number of points.
  defp queries(totals) do
    all = totals |> Enum.map(&points/1) |> Enum.sum()

    for %{tags: %{"container_id" => id}} = total <- totals,
        fields <- groups(),
        # A field that was never measured cannot be selected.
        names = for(%{name: name} <- fields, measured?(total, name), do: name),
        names != [] do
      %{fields: fields, names: names, id: id, points: max(2, ceil(@resolution * points(total) / all))}
    end
  end

  defp measured?(%{values: values}, name), do: match?(%{count: count} when count > 0, values[name])

  defp points(%{values: values}), do: for({_name, %{count: count}} <- values, do: count) |> Enum.max(fn -> 0 end)

  defp run(queries, database, options, max_gap_us) do
    queries
    |> Task.async_stream(&{&1.fields, select(database, options, max_gap_us, &1)},
      max_concurrency: @concurrency,
      timeout: :infinity
    )
    |> Enum.reduce_while({:ok, []}, fn
      {:ok, {fields, {:ok, segments}}}, {:ok, found} -> {:cont, {:ok, [{fields, Enum.reject(segments, &(&1 == []))} | found]}}
      {:ok, {_fields, {:error, reason}}}, _found -> {:halt, {:error, reason}}
    end)
  end

  defp totals(database, options) do
    options = options ++ [aggregate: [:count, :mean, :max], group_by: ["container_id"]]

    case TempoDB.query(database, Metrics.measurement(), options) do
      # Nothing was ever stored
      {:error, :unknown_measurement} -> {:ok, []}
      result -> result
    end
  end

  defp select(database, options, max_gap_us, query) do
    options =
      options
      |> Keyword.update!(:tags, &Map.put(&1, "container_id", query.id))
      |> Keyword.merge(
        select: query.names,
        downsample: :multivariate,
        resolution: {:points, query.points},
        max_gap: {:milliseconds, div(max_gap_us, 1_000)},
        segments: true
      )

    TempoDB.query(database, Metrics.measurement(), options)
  end

  # A point that lacks a field is skipped for all fields of its query. These come and go together.
  defp groups, do: Metrics.fields() |> Enum.group_by(& &1.group) |> Map.values()

  defp series(field, segments, totals, step_us, max_gap_us) do
    stretches =
      segments
      |> Enum.map(fn points ->
        points =
          for point <- points, value = point.fields[field.name], do: {DateTime.to_unix(point.timestamp, :microsecond), value}

        if field.kind == :counter, do: rates(points, step_us), else: points
      end)
      |> Enum.reject(&(&1 == []))
      |> join(max_gap_us)

    series = Map.put(summary(field, stretches, totals), :stretches, stretches)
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
  # rate covers at least a step, so that short ones do not look like peaks.
  defp rates([], _step_us), do: []

  defp rates([{time, value} | points], step_us) do
    {rates, since, last, _value, rise} =
      Enum.reduce(points, {[], time, time, value, 0}, fn {time, value}, {rates, since, _last, before, rise} ->
        rise = rise + rise(before, value)

        if time - since >= step_us,
          do: {[{time, per_second(rise, time - since)} | rates], time, time, value, 0},
          else: {rates, since, time, value, rise}
      end)

    # Shorter than a step as a whole
    if rates == [] and last > since, do: [{last, per_second(rise, last - since)}], else: Enum.reverse(rates)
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

  defp summary(%{kind: :gauge, name: name}, _stretches, totals) do
    case for(%{values: %{^name => %{count: count} = value}} <- totals, count > 0, do: value) do
      [] -> %{average: nil, peak: nil}
      values -> %{average: weighted(Enum.map(values, &{&1.mean, &1.count})), peak: values |> Enum.map(& &1.max) |> Enum.max()}
    end
  end

  defp summary(%{kind: :counter}, stretches, _totals) do
    case List.flatten(stretches) do
      [] ->
        %{average: nil, peak: nil}

      points ->
        %{average: weighted(Enum.flat_map(stretches, &with_seconds/1)), peak: points |> Enum.map(&elem(&1, 1)) |> Enum.max()}
    end
  end

  # The time before the first rate is not known here; it counts as much as the next one.
  defp with_seconds([{_time, rate}]), do: [{rate, 1}]

  defp with_seconds([{first, rate}, {second, _} | _] = points) do
    later = Enum.zip_with(points, tl(points), fn {before, _}, {time, rate} -> {rate, time - before} end)
    [{rate, second - first} | later]
  end

  defp weighted(values) do
    {sum, weight} = Enum.reduce(values, {0, 0}, fn {value, weight}, {sum, total} -> {sum + value * weight, total + weight} end)
    sum / weight
  end
end
