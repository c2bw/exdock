defmodule Exdock.Metrics.HistoryTest do
  # Changes the interval for all tests.
  use ExUnit.Case, async: false

  alias Exdock.Metrics.History

  @moduletag :tmp_dir
  @now ~U[2026-12-25 12:00:00.000000Z]

  setup %{tmp_dir: dir} do
    clock = fn -> DateTime.to_unix(@now, :microsecond) end
    %{db: start_supervised!({TempoDB, path: Path.join(dir, "metrics"), clock: clock})}
  end

  test "is empty before anything was stored", %{db: db} do
    assert {:ok, history} = fetch(db, "1h")

    assert Enum.all?(history.series, fn {_name, series} ->
             Map.delete(series, :sums) == %{stretches: [], average: nil, peak: nil}
           end)

    assert history.database_us >= 0
  end

  test "keeps every point of a short timeframe and only this container", %{db: db} do
    write(db, for(ago <- [20, 10, 0], do: {ago, "a", %{pids: ago}}))
    write(db, [{10, "a", %{pids: 99}}], "other")
    write(db, [{3_700, "a", %{pids: 77}}])
    # The end of the range is not part of it
    assert values(db, "1h", "pids") == [20, 10]
  end

  test "counters become rates per second", %{db: db} do
    write(db, for({ago, bytes} <- [{31, 1_000}, {21, 2_000}, {1, 6_000}], do: {ago, "a", %{disk_read_bytes: bytes}}))
    assert values(db, "30m", "disk_read_bytes") == [100.0, 200.0]
  end

  test "a restart counts from zero and a new container starts over", %{db: db} do
    write(db, [
      {41, "a", %{disk_read_bytes: 5_000}},
      {31, "a", %{disk_read_bytes: 100}},
      {21, "b", %{disk_read_bytes: 90_000}},
      {11, "b", %{disk_read_bytes: 90_050}}
    ])

    assert values(db, "30m", "disk_read_bytes") == [10.0, 5.0]
  end

  test "a long timeframe has few points, with the average and the peak of all of them", %{db: db} do
    peak = 4_321

    write(
      db,
      for(
        ago <- 86_390..10//-10,
        do: {ago, "a", %{pids: if(ago == 50_000, do: peak, else: rem(ago, 70)), disk_read_bytes: (86_400 - ago) * 5}}
      )
    )

    assert %{stretches: [points], average: average, peak: ^peak} = series(db, "24h", "pids")
    assert length(points) in 300..400
    assert Enum.any?(points, &(elem(&1, 1) == peak))
    assert_in_delta average, 30.5, 0.1

    assert %{stretches: [rates], average: 5.0, peak: 5.0} = series(db, "24h", "disk_read_bytes")
    assert length(rates) in 100..400
    assert Enum.all?(rates, &(elem(&1, 1) == 5.0))
  end

  test "a time without measurements divides the points and adds no rate", %{db: db} do
    write(
      db,
      for({ago, bytes} <- [{920, 0}, {910, 100}, {20, 90_000}, {10, 90_300}], do: {ago, "a", %{disk_read_bytes: bytes, pids: 1}})
    )

    assert [[_, _], [_, _]] = series(db, "30m", "pids").stretches
    assert [[{_, 10.0}], [{_, 30.0}]] = series(db, "30m", "disk_read_bytes").stretches
  end

  # Each has 100 B/s for 10 seconds and nothing for 20 seconds.
  for {name, points} <- [
        {"one stretch", [{40, "a", 0}, {30, "a", 1_000}, {10, "a", 1_000}]},
        {"a time without measurements", [{920, "a", 0}, {910, "a", 1_000}, {30, "a", 9_000}, {20, "a", 9_000}, {10, "a", 9_000}]},
        {"a container that was created again", [{60, "a", 0}, {50, "a", 1_000}, {30, "b", 0}, {10, "b", 0}]}
      ] do
    test "the average of a counter weighs every rate by its measured time: #{name}", %{db: db} do
      write(db, for({ago, id, bytes} <- unquote(Macro.escape(points)), do: {ago, id, %{disk_read_bytes: bytes}}))
      assert_in_delta series(db, "30m", "disk_read_bytes").average, 33.33, 0.01
    end
  end

  test "a container that was created again continues the line", %{db: db} do
    write(db, for({ago, id} <- [{40, "a"}, {30, "a"}, {20, "b"}, {10, "b"}], do: {ago, id, %{pids: ago}}))
    assert %{stretches: [points], average: 25.0, peak: 40} = series(db, "30m", "pids")
    assert Enum.map(points, &elem(&1, 1)) == [40, 30, 20, 10]
  end

  test "sums start at zero and never fall", %{db: db} do
    write(db, [
      {900, "a", %{network_rx_bytes: 5_000}},
      {890, "a", %{network_rx_bytes: 5_100}},
      # Restarted
      {880, "a", %{network_rx_bytes: 30}},
      # Not measured for a while, but Docker went on counting
      {60, "a", %{network_rx_bytes: 1_030}},
      # Created again, and rolled back
      {50, "b", %{network_rx_bytes: 7}},
      {40, "a", %{network_rx_bytes: 1_033}}
    ])

    assert %{sums: [before, later]} = series(db, "30m", "network_rx_bytes")
    assert Enum.map(before, &elem(&1, 1)) == [0, 100, 130]
    assert Enum.map(later, &elem(&1, 1)) == [1_130, 1_137, 1_140]
    assert later == Enum.sort(later)
    refute Map.has_key?(series(db, "30m", "cpu_time_ns"), :sums)
  end

  # Docker reports no disk use before the first access, for example.
  test "a field that is missing at first does not hide the others", %{db: db} do
    write(db, [
      {30, "a", %{pids: 1, cpu_time_ns: 0}},
      {20, "a", %{pids: 2, cpu_time_ns: 10}},
      {10, "a", %{pids: 3, cpu_time_ns: 20, disk_read_bytes: 1}}
    ])

    assert values(db, "30m", "pids") == [1, 2, 3]
    assert values(db, "30m", "cpu_time_ns") == [1.0, 1.0]
    assert values(db, "30m", "network_rx_bytes") == []
  end

  test "reads a container that was created many times with as few queries as any other", %{db: db} do
    points = fn ids -> for n <- 1..120, do: {n * 10, "id#{rem(n, ids)}", %{pids: n, disk_read_bytes: 5_000 - n}} end
    write(db, points.(1), "once")
    write(db, points.(30))

    assert length(queries(fn -> fetch(db, "1h") end)) == length(queries(fn -> fetch(db, "1h", "once") end))
    assert Enum.sort(values(db, "1h", "pids")) == Enum.to_list(1..120)
  end

  test "reads more points than fit in one query group by group", %{db: db, tmp_dir: dir} do
    points = for n <- 1..300, do: {n * 10, "id#{rem(n, 3)}", %{pids: n, cpu_percent: n / 3, cpu_time_ns: n, disk_read_bytes: n}}
    clock = fn -> DateTime.to_unix(@now, :microsecond) end
    small = start_supervised!({TempoDB, path: Path.join(dir, "small"), clock: clock, max_result_bytes: 300 * 60}, id: :small)
    write(db, points)
    write(small, points)

    {:ok, expected} = fetch(db, "1h")

    queries =
      queries(fn ->
        {:ok, history} = fetch(small, "1h")
        assert history.series == expected.series
      end)

    assert {:downsample, :result_too_large} in queries
    assert Enum.count(queries, &(&1 == {:downsample, :ok})) == 3
  end

  test "knows its timeframes" do
    assert ["30m" | _] = ids = Enum.map(History.timeframes(), & &1.id)
    assert List.last(ids) == "30d"
    assert History.timeframe("5y") == :error
  end

  test "a slow interval is no gap", %{db: db} do
    seconds = Application.fetch_env!(:exdock, :metrics_interval_seconds)
    on_exit(fn -> Application.put_env(:exdock, :metrics_interval_seconds, seconds) end)
    write(db, for(ago <- [1_200, 600, 10], do: {ago, "a", %{pids: 1}}))

    assert length(series(db, "30m", "pids").stretches) == 3
    Application.put_env(:exdock, :metrics_interval_seconds, 600)
    assert length(series(db, "30m", "pids").stretches) == 1
  end

  test "offers no timeframe that is longer than needed for what is kept" do
    last = fn days -> days |> History.timeframes() |> List.last() |> Map.fetch!(:id) end
    assert Enum.map([1, 5, 7, 30, 365], last) == ["24h", "7d", "7d", "30d", "30d"]
  end

  defp write(db, points, name \\ "web") do
    entries =
      for {ago, id, fields} <- points do
        tags = %{node: "node", container: name, container_id: id}
        {"container", fields, tags: tags, timestamp: DateTime.add(@now, -ago, :second)}
      end

    assert :ok = TempoDB.write_batch(db, entries)
  end

  defp fetch(db, id, name \\ "web") do
    {:ok, timeframe} = History.timeframe(id)
    History.fetch("node", name, timeframe, @now, db)
  end

  # Kinds and results of the queries that read something
  defp queries(fun) do
    handler = "history-test-#{System.unique_integer()}"
    :telemetry.attach(handler, [:tempo_db, :query, :stop], &__MODULE__.pass_on/4, self())
    fun.()
    :telemetry.detach(handler)
    received([])
  end

  def pass_on(_event, _measurements, about, test), do: send(test, {:query, about.kind, about.result})

  defp received(queries) do
    receive do
      {:query, _kind, :unknown_column} -> received(queries)
      {:query, kind, result} -> received([{kind, result} | queries])
    after
      0 -> queries
    end
  end

  defp series(db, id, field) do
    {:ok, history} = fetch(db, id)
    history.series[field]
  end

  defp values(db, id, field), do: for(stretch <- series(db, id, field).stretches, {_time, value} <- stretch, do: value)
end
