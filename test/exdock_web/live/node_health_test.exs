defmodule ExdockWeb.NodeHealthTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias ExdockWeb.Commons.ContainerCells
  alias ExdockWeb.Commons.NodeSummary.Health

  test "draws one named square per container, including stopped ones" do
    cells = [%{name: "api", state: :updated}, %{name: "db", state: :stopped}, %{name: "old", state: :stopped}]
    document = render(cells)

    assert count(document, "[data-role='container-cells'][data-size='medium'] > span") == 3
    assert count(document, "[data-role='container-cells'] > [data-state='stopped']") == 2
    assert count(document, "[data-role='container-cells'] > [title='api: up to date']") == 1
    assert document |> LazyHTML.query("[data-role='container-legend']") |> LazyHTML.text() =~ "2 stopped"
  end

  test "omits the squares of a node without containers" do
    assert count(render([]), "[data-role='container-cells']") == 0
  end

  test "squares shrink as containers are added" do
    assert Enum.map([1, 40, 41, 100, 101], &ContainerCells.size/1) == [:medium, :medium, :small, :small, :tiny]
  end

  defp render(cells) do
    containers = %{running: %{containers_count: 1}, combined: %{containers_count: length(cells)}}

    (&Health.render/1)
    |> render_component(%{model: %{metrics: []}, containers: containers, cells: cells})
    |> LazyHTML.from_fragment()
  end

  defp count(document, selector), do: document |> LazyHTML.query(selector) |> Enum.count()
end
