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
    assert Enum.all?(history.series, fn {_name, points} -> points == [] end)
    assert history.database_us >= 0
  end

  test "keeps every point of a short timeframe and only this container", %{db: db} do
    write(db, for(ago <- [20, 10, 0], do: {ago, "a", %{pids: ago}}))
    write(db, [{10, "a", %{pids: 99}}], "other")
    write(db, [{3_700, "a", %{pids: 77}}])
    # The end of the range is not part of it
    assert values(db, "1h", "pids") == [20.0, 10.0]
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

  test "combines points into buckets with their average and peak", %{db: db} do
    # One bucket of five minutes, twice
    write(db, for({ago, value} <- [{590, 10}, {580, 30}, {290, 5}, {280, 5}], do: {ago, "a", %{pids: value}}))
    assert [{_, 20.0, 30.0}, {_, 5.0, 5.0}] = points(db, "24h", "pids")
  end

  test "rates and buckets continue where the reading is divided", %{db: db} do
    # Constant growth over ten days: every rate is the same, wherever a part ends.
    write(db, for(hour <- 240..1//-1, do: {hour * 3_600, "a", %{disk_read_bytes: (240 - hour) * 7_200}}))
    rates = values(db, "30d", "disk_read_bytes")
    assert length(rates) in 119..121
    assert Enum.all?(rates, &(&1 == 2.0))
  end

  test "knows its timeframes" do
    assert ["30m" | _] = ids = Enum.map(History.timeframes(), & &1.id)
    assert List.last(ids) == "30d"
    assert History.timeframe("5y") == :error
  end

  # Otherwise the charts show gaps between the points.
  test "the expected distance of points is never below the interval", %{db: db} do
    seconds = Application.fetch_env!(:exdock, :metrics_interval_seconds)
    on_exit(fn -> Application.put_env(:exdock, :metrics_interval_seconds, seconds) end)

    for {interval, id, step} <- [{10, "1h", 10}, {600, "1h", 600}, {600, "24h", 600}, {600, "30d", 7_200}] do
      Application.put_env(:exdock, :metrics_interval_seconds, interval)
      assert {:ok, %{step_us: step_us}} = fetch(db, id)
      assert step_us == step * 1_000_000
    end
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

  defp fetch(db, id) do
    {:ok, timeframe} = History.timeframe(id)
    History.fetch("node", "web", timeframe, @now, db)
  end

  defp points(db, id, field) do
    {:ok, history} = fetch(db, id)
    history.series[field]
  end

  defp values(db, id, field), do: db |> points(id, field) |> Enum.map(&elem(&1, 1))
end
