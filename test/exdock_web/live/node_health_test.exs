defmodule ExdockWeb.NodeHealthTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias ExdockWeb.Commons.NodeSummary.Health

  test "draws one bar per container, including stopped ones" do
    model = %{metrics: [], status: %{items: [%{label: "Updated", count: 3}, %{label: "Outdated", count: 0}]}}
    containers = %{running: %{containers_count: 3}, combined: %{containers_count: 5}}

    document =
      (&Health.render/1)
      |> render_component(%{model: model, containers: containers})
      |> LazyHTML.from_fragment()

    assert count(document, "[data-role='container-bars'] > span") == 5
    assert count(document, "[data-role='container-bars'] > [title='stopped']") == 2
  end

  defp count(document, selector), do: document |> LazyHTML.query(selector) |> Enum.count()
end
