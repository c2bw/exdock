defmodule Exdock.ReadModel.ClusterNode do
  @moduledoc "Public connected-node projection consumed by delivery layers."

  alias Exdock.ReadModel.Value

  defstruct [:node, :fetched_at, :settings, metadata: %{}, live_updates: :off]

  @type t :: %__MODULE__{
          node: String.t(),
          fetched_at: DateTime.t() | nil,
          metadata: map(),
          settings: map(),
          live_updates: Exdock.Domain.Node.live_updates()
        }

  def from_domain(%__MODULE__{} = node), do: node

  @spec from_domain(map()) :: t()
  def from_domain(%{node: node, fetched_at: fetched_at, metadata: metadata, settings: settings} = data) do
    %__MODULE__{
      node: node,
      fetched_at: fetched_at,
      metadata: Value.project(metadata),
      settings: Value.project(settings),
      live_updates: Map.get(data, :live_updates, :off)
    }
  end
end
