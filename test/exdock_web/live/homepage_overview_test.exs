defmodule ExdockWeb.HomepageOverviewTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias ExdockWeb.HomepageLive.Overview

  test "leads with problems, then updates, then unchecked containers" do
    assert tone([:problem, :outdated, :unknown]) == ["problem"]
    assert tone([:outdated, :unknown, :updated]) == ["outdated"]
    assert tone([:unknown, :updated, :stopped]) == ["unknown"]
    assert tone([:updated, :stopped]) == ["updated"]
    assert tone([]) == ["unknown"]
  end

  test "shows every container on the map and matching totals" do
    document = render_overview([:problem, :outdated, :outdated, :updated, :stopped])

    assert document |> LazyHTML.query("#fleet-map .container-cell") |> Enum.count() == 5
    assert document |> LazyHTML.query(".cluster-ring-arc") |> Enum.count() == 4
    assert text(document, "#overview-containers") =~ "of 5 running"
    assert text(document, "#overview-problems dd") =~ "1"
    assert text(document, "#overview-updates dd") =~ "2"
  end

  test "offers the update check only while containers are unchecked" do
    refute Enum.empty?(LazyHTML.query(render_overview([:unknown]), "#check-updates-button"))
    assert Enum.empty?(LazyHTML.query(render_overview([:updated]), "#check-updates-button"))
  end

  test "shows each node's status icons beside its name" do
    cog = %{icon: "hero-cog", color: "text-warning"}

    indicators = %{
      "node-a" => %{
        state_icons: %{restarting: cog, recently_started: nil},
        staleness: %{icon: "hero-clock", color: "text-success", text: "2s ago"}
      }
    }

    document = render_overview([:updated], indicators)

    assert document |> LazyHTML.query("#fleet-map .fleet-node [data-lifecycle='restarting']") |> Enum.count() == 1
    assert document |> LazyHTML.query("#fleet-map .fleet-node [data-lifecycle='just-started']") |> Enum.empty?()
    assert document |> LazyHTML.query("#fleet-map .fleet-node [title='Updated 2s ago'] .hero-clock") |> Enum.count() == 1

    [label] = document |> LazyHTML.query("#fleet-map .fleet-node") |> LazyHTML.attribute("aria-label")
    assert label == "node-a: 1 container, updated 2s ago, a container is restarting"
  end

  defp tone(states), do: states |> render_overview() |> LazyHTML.query("#cluster-overview") |> LazyHTML.attribute("data-tone")

  defp render_overview(states, indicators \\ %{}) do
    cells = states |> Enum.with_index() |> Enum.map(fn {state, index} -> %{name: "app-#{index}", state: state} end)

    info = %{
      containers: %{running: %{stacks_count: 2}, combined: %{stacks_count: 3}},
      images: %{in_use: %{images_count: 5}, combined: %{images_count: 8}}
    }

    (&Overview.render/1)
    |> render_component(%{info: info, nodes_count: 1, fleet: [{"node-a", cells}], indicators: indicators})
    |> LazyHTML.from_fragment()
  end

  defp text(document, selector), do: document |> LazyHTML.query(selector) |> LazyHTML.text()
end
