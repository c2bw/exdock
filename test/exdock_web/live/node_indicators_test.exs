defmodule ExdockWeb.NodeIndicatorsTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias ExdockWeb.Commons.NodeSummary.{Indicators, ViewModel}

  @icon %{icon: "hero-cog", color: "text-warning"}
  @clock %{icon: "hero-clock", color: "text-success", text: "2s ago"}

  test "shows the clock and each lifecycle icon that applies" do
    document = render_indicators(%{restarting: @icon, recently_started: @icon}, @clock)

    assert count(document, ".hero-clock") == 1
    assert count(document, "[data-lifecycle='restarting'] .hero-cog") == 1
    assert count(document, "[data-lifecycle='just-started'] .hero-cog") == 1
  end

  test "drops the clock text when compact" do
    icons = %{restarting: nil, recently_started: nil}

    assert icons |> render_indicators(@clock) |> LazyHTML.text() =~ "Updated 2s ago"
    compact = render_indicators(icons, @clock, compact?: true)
    refute LazyHTML.text(compact) =~ "Updated"
    assert count(compact, "[title='Updated 2s ago'] .hero-clock") == 1
  end

  test "shows nothing for a stable node that was never refreshed" do
    document = render_indicators(%{restarting: nil, recently_started: nil}, %{icon: nil, color: nil, text: nil})

    assert count(document, "span") == 0
  end

  test "live updates replace the clock, and a lost stream is shown next to it" do
    icons = %{restarting: nil, recently_started: nil}
    now = ~U[2026-12-25 12:00:00Z]
    info = %{containers: %{combined: %{restarting?: false, latest_started_at: nil}}}

    render = fn status ->
      model = ViewModel.indicators(info, %{fetched_at: DateTime.add(now, -2, :hour), live_updates: status}, now)
      (&Indicators.render/1) |> render_component(%{model: %{model | state_icons: icons}}) |> LazyHTML.from_fragment()
    end

    live = render.(:live)
    assert count(live, "[data-live-updates='live']") == 1
    assert count(live, ".hero-clock") == 0

    for status <- [:down, :unsupported] do
      document = render.(status)
      assert count(document, "[data-live-updates='#{status}']") == 1
      assert count(document, ".hero-clock") == 1
    end

    for status <- [:off, :starting] do
      document = render.(status)
      assert count(document, "[data-live-updates]") == 0
      assert count(document, ".hero-clock") == 1
    end
  end

  defp render_indicators(state_icons, staleness, opts \\ []) do
    (&Indicators.render/1)
    |> render_component(Map.new([model: %{state_icons: state_icons, staleness: staleness}] ++ opts))
    |> LazyHTML.from_fragment()
  end

  defp count(document, selector), do: document |> LazyHTML.query(selector) |> Enum.count()
end
