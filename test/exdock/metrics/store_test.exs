defmodule Exdock.Metrics.StoreTest do
  # The name of the database is shared.
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias Exdock.Metrics.Store

  @moduletag :tmp_dir

  setup %{tmp_dir: dir}, do: %{path: Path.join(dir, "metrics")}

  test "creates nothing until there is something to write, then keeps it", %{path: path} do
    store = start_supervised!({Store, path: path})
    :sys.get_state(store)
    refute File.exists?(path)
    assert {:error, :closed} = TempoDB.latest(Store.database(), "container")

    write(store)
    assert {:ok, _point} = TempoDB.latest(Store.database(), "container")

    # Opened again on its own, so that old points also expire while the setting is off
    stop_supervised!(Store)
    assert {:error, :closed} = TempoDB.latest(Store.database(), "container")
    :sys.get_state(start_supervised!({Store, path: path}))
    assert {:ok, _point} = TempoDB.latest(Store.database(), "container")
  end

  test "a shorter retention applies to what is stored already", %{path: path} do
    days = Application.fetch_env!(:exdock, :metrics_retention_days)
    on_exit(fn -> Application.put_env(:exdock, :metrics_retention_days, days) end)

    store = start_supervised!({Store, path: path})

    for ago <- [5, 1],
        do: Store.write([{"container", %{pids: ago}, timestamp: DateTime.add(DateTime.utc_now(), -ago, :day)}], store)

    :sys.get_state(store)
    assert {:ok, [_, _]} = TempoDB.query(Store.database(), "container")
    stop_supervised!(Store)

    Application.put_env(:exdock, :metrics_retention_days, 3)
    :sys.get_state(start_supervised!({Store, path: path}))
    assert {:ok, [_only_yesterday]} = TempoDB.query(Store.database(), "container")
  end

  test "keeps points for 30 days", %{path: path} do
    store = start_supervised!({Store, path: path})
    write(store)
    old = DateTime.add(DateTime.utc_now(), -31, :day)
    assert {:error, {:expired, _}} = TempoDB.write(Store.database(), "container", %{pids: 1}, timestamp: old)
  end

  test "survives a directory that cannot be used, says so once, and recovers", %{path: path} do
    File.write!(path, "not a directory")
    store = start_supervised!({Store, path: path})

    log =
      capture_log(fn ->
        write(store)
        write(store)
      end)

    assert log |> String.split("cannot be stored") |> length() == 2

    File.rm!(path)
    write(store)
    assert {:ok, _point} = TempoDB.latest(Store.database(), "container")
  end

  test "opens the database again after it crashed", %{path: path} do
    store = start_supervised!({Store, path: path})
    write(store)
    database = GenServer.whereis(Store.database())
    monitor = Process.monitor(database)

    capture_log(fn ->
      Process.exit(database, :kill)
      assert_receive {:DOWN, ^monitor, :process, _pid, _reason}
      :sys.get_state(store)
      write(store)
    end)

    assert {:ok, points} = TempoDB.query(Store.database(), "container")
    assert length(points) == 2
  end

  defp write(store) do
    Store.write([{"container", %{pids: 1}, tags: %{node: "node"}}], store)
    :sys.get_state(store)
  end
end
