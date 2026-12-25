defmodule ExdockWeb.ContainersLive.MetricsTest do
  # The metrics database has a fixed name.
  use ExdockWeb.LiveCase, async: false

  import Phoenix.LiveViewTest

  alias Exdock.Metrics.Store
  alias Exdock.Runtime.{Coordinator, Mutation}
  alias ExdockWeb.ContainersLiveTest.ContainerManagerHarness

  @moduletag :tmp_dir
  @metrics "#container-manager-componentmetrics"

  setup %{tmp_dir: dir}, do: %{store: start_supervised!({Store, path: Path.join(dir, "metrics")})}

  test "draws a chart for every metric and says how long the database took", %{conn: conn, store: store} do
    write(store, for(ago <- [30, 20, 10], do: {ago, %{"pids" => ago, "disk_read_bytes" => (30 - ago) * 1_000}}))
    view = open(conn)

    for %{name: name} <- Exdock.Metrics.fields(), do: assert(has_element?(view, "#{@metrics}-chart-#{name}"))
    assert has_element?(view, "#{@metrics}-chart-pids [data-role=latest]", "10")
    assert has_element?(view, "#{@metrics}-chart-pids .metric-chart-line")
    assert has_element?(view, "#{@metrics}-chart-disk_read_bytes [data-role=latest]", "1 KB/s")
    refute has_element?(view, "#{@metrics}-chart-cpu_percent .metric-chart-line")
    assert view |> element("#{@metrics}-database-time") |> render() =~ ~r/Database: [\d.]+ ms/
  end

  test "switches disk and network between rates and totals", %{conn: conn, store: store} do
    write(store, for(ago <- [30, 20, 10], do: {ago, %{"pids" => 7, "network_rx_bytes" => 500_000 - ago * 1_000}}))
    view = open(conn)
    assert has_element?(view, "#{@metrics}-view-rate[aria-pressed=true]")
    assert has_element?(view, "#{@metrics}-chart-network_rx_bytes [data-role=latest]", "1 KB/s")

    view |> element("#{@metrics}-view-total") |> render_click()
    assert has_element?(view, "#{@metrics}-view-total[aria-pressed=true]")
    assert view |> element("#{@metrics}-chart-network_rx_bytes [data-role=latest]") |> render() =~ ">20 KB<"
    assert has_element?(view, "#{@metrics}-chart-pids [data-role=latest]", "7")
  end

  test "draws no line across a time without measurements", %{conn: conn, store: store} do
    write(store, for(ago <- [900, 890, 20, 10], do: {ago, %{"pids" => 3}}))
    view = open(conn)
    lines = view |> render() |> LazyHTML.from_fragment() |> LazyHTML.query("#{@metrics}-chart-pids .metric-chart-line")
    assert Enum.count(lines) == 2
  end

  test "reads another timeframe and ignores an unknown one", %{conn: conn, store: store} do
    write(store, [{7_200, %{"pids" => 42}}])
    collect(true, %{"container_stats" => true})
    view = open(conn)
    assert has_element?(view, "#{@metrics}-empty", "every 10 seconds")
    assert has_element?(view, "#{@metrics}-timeframe-1h[aria-pressed=true]")

    view |> element("#{@metrics}-timeframe-3h") |> render_click()
    render_async(view)
    assert has_element?(view, "#{@metrics}-timeframe-3h[aria-pressed=true]")
    assert has_element?(view, "#{@metrics}-chart-pids [data-role=latest]", "42")

    view |> element("#{@metrics}-timeframe-3h") |> render_click(%{"timeframe" => "5y"})
    assert has_element?(view, "#{@metrics}-timeframe-3h[aria-pressed=true]")
  end

  test "says why there is nothing to show", %{conn: conn} do
    for {enabled?, metadata, text} <- [
          {true, %{}, "not connected"},
          {false, %{"container_stats" => true}, "Turn on"},
          {true, %{"container_stats" => false}, "too old"},
          {true, %{"container_stats" => true}, "every 10 seconds"}
        ] do
      collect(enabled?, metadata)
      assert conn |> open() |> has_element?("#{@metrics}-empty", text)
    end
  end

  test "reads nothing before the tab is opened", %{conn: conn} do
    {:ok, view, _html} = live_isolated(conn, ContainerManagerHarness)
    assert has_element?(view, "#{@metrics}[aria-busy=false]")
  end

  defp open(conn) do
    {:ok, view, _html} = live_isolated(conn, ContainerManagerHarness)
    view |> element("#container-manager-componenttab-metrics") |> render_click()
    render_async(view, 2_000)
    view
  end

  defp collect(enabled?, metadata) do
    :ok = GenServer.call(Coordinator, {:commit_state_change, Mutation.user_setting!(:container_metrics, enabled?)})
    :ok = Coordinator.node_is_up("harness_node", Map.put(metadata, "platform", "linux/amd64"))
  end

  defp write(store, points) do
    now = DateTime.utc_now()
    tags = %{"node" => "harness_node", "container" => "api", "container_id" => "id"}
    Store.write(for({ago, fields} <- points, do: {"container", fields, tags: tags, timestamp: DateTime.add(now, -ago)}), store)
    :sys.get_state(store)
  end
end
