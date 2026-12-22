defmodule ExdockWeb.HomepageOverviewTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias ExdockWeb.HomepageLive.Overview

  test "shows totals, a capped decision list, and the unchecked prompt" do
    attention =
      [%{node: "node-a", name: "broken", kind: :errored, priority: 3}] ++
        for index <- 1..7, do: %{node: "node-a", name: "app-#{index}", kind: :outdated, priority: 3}

    document = render_overview(attention, outdated: 7, unknown: 2)

    assert text(document, "#overview-problems dd") =~ "1"
    assert text(document, "#overview-updates dd") =~ "7"
    assert document |> LazyHTML.query("#attention-list li") |> Enum.count() == 6
    assert text(document, "#attention-list") =~ "2 more"
    assert text(document, "#unchecked-notice") =~ "2 running containers have"
  end

  test "omits the decision list and prompt when everything is current" do
    document = render_overview([], outdated: 0, unknown: 0)

    assert LazyHTML.query(document, "#attention-list") |> Enum.empty?()
    assert LazyHTML.query(document, "#unchecked-notice") |> Enum.empty?()
  end

  defp render_overview(attention, counts) do
    status = Map.new(counts, fn {key, count} -> {key, %{count: count}} end)

    info = %{
      containers: %{
        running: %{containers_count: 9, stacks_count: 2, counters: %{status: status}},
        combined: %{containers_count: 10, stacks_count: 3}
      },
      images: %{in_use: %{images_count: 5}, combined: %{images_count: 8}}
    }

    (&Overview.render/1)
    |> render_component(%{info: info, nodes_count: 1, attention: attention})
    |> LazyHTML.from_fragment()
  end

  defp text(document, selector), do: document |> LazyHTML.query(selector) |> LazyHTML.text()
end
