defmodule ExdockWeb.HomepageLive.Presentation do
  @moduledoc """
  Builds projection-driven homepage rows.

  The page clock changes every few seconds. Keeping sorted nodes and resource
  aggregation in assigns avoids rebuilding stable presentation data on those
  clock-only renders.
  """

  alias Exdock.ReadModel.Container
  alias ExdockWeb.Commons.NodeSummary.ResourceSummary

  @type container_state :: :problem | :outdated | :updated | :unknown | :stopped
  @type t :: %__MODULE__{
          node_rows: [{String.t(), map()}],
          resource_rows: map(),
          fleet: [{String.t(), [%{name: String.t(), state: container_state()}]}]
        }

  @known_image_statuses [:unknown, :outdated, :updated]

  defstruct node_rows: [], resource_rows: %{}, fleet: []

  @spec build(map(), map(), map()) :: t()
  def build(cluster_info, extended_by_node, containers_by_node \\ %{}) do
    %__MODULE__{
      node_rows: node_rows(cluster_info),
      resource_rows: resource_rows(extended_by_node),
      fleet: fleet(containers_by_node)
    }
  end

  @spec with_cluster_info(t(), map()) :: t()
  def with_cluster_info(%__MODULE__{} = presentation, cluster_info) do
    %{presentation | node_rows: node_rows(cluster_info)}
  end

  @spec with_containers(t(), map(), map()) :: t()
  def with_containers(%__MODULE__{} = presentation, extended_by_node, containers_by_node \\ %{}) do
    %{
      presentation
      | resource_rows: resource_rows(extended_by_node),
        fleet: fleet(containers_by_node)
    }
  end

  # One entry per container, grouped by node and ordered by state so that equal
  # states sit together on the map.
  defp fleet(containers_by_node) do
    containers_by_node
    |> Enum.sort_by(&elem(&1, 0))
    |> Enum.map(fn {node, containers} ->
      cells = Enum.map(containers, &%{name: Container.key(&1).name, state: container_state(&1)})
      {to_string(node), Enum.sort_by(cells, &{state_order(&1.state), &1.name})}
    end)
  end

  defp container_state(container) do
    status = Container.image_status(container)

    cond do
      Container.restarting?(container) -> :problem
      not Container.running?(container) -> :stopped
      status in @known_image_statuses -> status
      true -> :problem
    end
  end

  defp state_order(state), do: Enum.find_index([:problem, :outdated, :updated, :unknown, :stopped], &(&1 == state))

  defp node_rows(%{by_node_string: nodes}) when is_map(nodes), do: Enum.sort(nodes)
  defp node_rows(_cluster_info), do: []

  defp resource_rows(containers_by_node) when is_map(containers_by_node) do
    Map.new(containers_by_node, fn {node, containers} ->
      {node, ResourceSummary.rows(containers)}
    end)
  end

  defp resource_rows(_containers_by_node), do: %{}
end
