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

  @spec settings_changed(State.t(), State.t()) :: [Effects.effect()]
  def settings_changed(%State{settings: %Storage.Settings{}} = state, %State{settings: %Storage.Settings{}} = previous) do
    if enabled?(state) == enabled?(previous),
      do: [],
      else: state.cluster.storage |> Storage.Nodes.list() |> Enum.flat_map(&ask(state, &1))
  end

  def settings_changed(%State{}, %State{}), do: []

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
