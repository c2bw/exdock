defmodule ExdockWeb.HomepageOverviewTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias ExdockWeb.HomepageLive.Overview

  test "shows totals and the unchecked prompt" do
    document = render_overview(1, outdated: 7, unknown: 2)

    assert text(document, "#overview-problems dd") =~ "1"
    assert text(document, "#overview-updates dd") =~ "7"
    assert text(document, "#unchecked-notice") =~ "2 running containers have"
  end

  test "omits the prompt when everything is current" do
    document = render_overview(0, outdated: 0, unknown: 0)

    assert LazyHTML.query(document, "#unchecked-notice") |> Enum.empty?()
  end

  defp render_overview(problems, counts) do
    status = Map.new(counts, fn {key, count} -> {key, %{count: count}} end)

    info = %{
      containers: %{
        running: %{containers_count: 9, stacks_count: 2, counters: %{status: status}},
        combined: %{containers_count: 10, stacks_count: 3}
      },
      images: %{in_use: %{images_count: 5}, combined: %{images_count: 8}}
    }

    (&Overview.render/1)
    |> render_component(%{info: info, nodes_count: 1, problems: problems})
    |> LazyHTML.from_fragment()
  end

  defp text(document, selector), do: document |> LazyHTML.query(selector) |> LazyHTML.text()
end
