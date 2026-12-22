defmodule ExdockWeb.HomepageLive.Presentation do
  @moduledoc """
  Builds projection-driven homepage rows.

  The page clock changes every few seconds. Keeping sorted nodes and resource
  aggregation in assigns avoids rebuilding stable presentation data on those
  clock-only renders.
  """

  alias Exdock.ReadModel.Container
  alias ExdockWeb.Commons.NodeSummary.ResourceSummary

  @type attention_kind :: :errored | :restarting | :outdated
  @type attention_item :: %{node: String.t(), name: String.t(), kind: attention_kind(), priority: integer()}
  @type t :: %__MODULE__{
          node_rows: [{String.t(), map()}],
          resource_rows: map(),
          attention: [attention_item()]
        }

  @healthy_image_statuses [:unknown, :outdated, :updated]
  @attention_order %{errored: 0, restarting: 1, outdated: 2}

  defstruct node_rows: [], resource_rows: %{}, attention: []

  @spec build(map(), map(), map()) :: t()
  def build(cluster_info, extended_by_node, containers_by_node \\ %{}) do
    %__MODULE__{
      node_rows: node_rows(cluster_info),
      resource_rows: resource_rows(extended_by_node),
      attention: attention(containers_by_node)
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
        attention: attention(containers_by_node)
    }
  end

  # Most urgent first; within a kind, the user's own container priority decides.
  defp attention(containers_by_node) do
    items =
      for {node, containers} <- containers_by_node,
          container <- containers,
          kind = attention_kind(container),
          do: %{node: node, name: container.name, kind: kind, priority: Container.priority(container)}

    Enum.sort_by(items, &{Map.fetch!(@attention_order, &1.kind), -&1.priority, &1.node, &1.name})
  end

  defp attention_kind(container) do
    cond do
      Container.restarting?(container) -> :restarting
      not Container.running?(container) -> nil
      Container.image_status(container) not in @healthy_image_statuses -> :errored
      Container.image_status(container) == :outdated -> :outdated
      true -> nil
    end
  end

  defp node_rows(%{by_node_string: nodes}) when is_map(nodes), do: Enum.sort(nodes)
  defp node_rows(_cluster_info), do: []

  defp resource_rows(containers_by_node) when is_map(containers_by_node) do
    Map.new(containers_by_node, fn {node, containers} ->
      {node, ResourceSummary.rows(containers)}
    end)
  end

  defp resource_rows(_containers_by_node), do: %{}
end
