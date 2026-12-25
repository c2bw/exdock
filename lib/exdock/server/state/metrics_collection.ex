defmodule Exdock.Server.State.MetricsCollection do
  @moduledoc """
  Decides which agents send periodic container statistics.

  One setting covers the whole cluster. Agents are asked when they connect and
  when the setting changes.
  """

  alias Exdock.Domain
  alias Exdock.Metrics
  alias Exdock.Server.State
  alias Exdock.Server.State.Change.Outcome
  alias Exdock.Server.State.Effects
  alias Exdock.Server.State.Storage

  @spec connected(Outcome.t() | term(), String.t()) :: Outcome.t() | term()
  def connected(%Outcome{state: %State{settings: %Storage.Settings{}} = state} = outcome, node),
    do: %{outcome | effects: outcome.effects ++ ask(state, node)}

  def connected(transition, _node), do: transition

  @doc "Tells the agents, and removes the last numbers from the pages when this was turned off."
  @spec settings_changed(State.t(), State.t()) :: {State.t(), [Effects.effect()]}
  def settings_changed(%State{settings: %Storage.Settings{}} = state, %State{settings: %Storage.Settings{}} = previous) do
    if enabled?(state) == enabled?(previous) do
      {state, []}
    else
      nodes = Storage.Nodes.list(state.cluster.storage)
      state = if enabled?(state), do: state, else: Enum.reduce(nodes, state, &clear_resources/2)
      {state, Enum.flat_map(nodes, &ask(state, &1)) ++ Effects.broadcasts([:containers])}
    end
  end

  def settings_changed(%State{} = state, %State{}), do: {state, []}

  defp clear_resources(node, %State{cluster: %{storage: storage} = cluster} = state) do
    containers = storage |> Storage.Containers.list_node(node) |> Enum.map(&Domain.Container.clear_resources/1)
    %{state | cluster: %{cluster | storage: Storage.Containers.set_node(storage, node, containers)}}
  end

  @spec enabled?(State.t()) :: boolean()
  def enabled?(%State{settings: %Storage.Settings{} = settings}), do: Storage.Settings.get(settings).container_metrics
  def enabled?(%State{}), do: false

  defp ask(%State{cluster: %{storage: storage}} = state, node) do
    case Storage.Nodes.get(storage, node) do
      %Domain.Node{metadata: %{"container_stats" => true}} ->
        [{:collect_stats, node, enabled?(state), Metrics.interval_seconds()}]

      _unsupported ->
        []
    end
  end
end
