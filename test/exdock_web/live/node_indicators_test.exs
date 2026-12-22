defmodule ExdockWeb.NodeIndicatorsTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias ExdockWeb.Commons.NodeSummary.Indicators

  @icon %{icon: "hero-cog", color: "text-warning"}
  @clock %{icon: "hero-clock", color: "text-success", text: "2s ago"}

  test "shows the clock and each lifecycle icon that applies" do
    document = render_indicators(%{restarting: @icon, recently_started: @icon}, @clock)

    assert count(document, ".hero-clock") == 1
    assert count(document, "[data-lifecycle='restarting'] .hero-cog") == 1
    assert count(document, "[data-lifecycle='just-started'] .hero-cog") == 1
  end

  test "shows nothing for a stable node that was never refreshed" do
    document = render_indicators(%{restarting: nil, recently_started: nil}, %{icon: nil, color: nil, text: nil})

    assert count(document, "span") == 0
  end

  defp render_indicators(state_icons, staleness) do
    (&Indicators.render/1)
    |> render_component(%{model: %{state_icons: state_icons, staleness: staleness}})
    |> LazyHTML.from_fragment()
  end

  defp count(document, selector), do: document |> LazyHTML.query(selector) |> Enum.count()
end
