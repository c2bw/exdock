defmodule Exdock.Server.State.LiveUpdates do
  @moduledoc """
  Decides which agents follow the events of their Docker Engine.

  One setting covers the whole cluster. Agents are asked when they connect and
  when a setting changes. What an agent reports back is kept with its node.
  """

  alias Exdock.Domain
  alias Exdock.Server.State
  alias Exdock.Server.State.Change.Outcome
  alias Exdock.Server.State.Effects
  alias Exdock.Server.State.Storage

  @spec connected(Outcome.t() | term(), String.t()) :: Outcome.t() | term()
  def connected(%Outcome{state: %State{settings: %Storage.Settings{}} = state} = outcome, node) do
    {state, effects} = apply_to(state, node)
    %{outcome | state: state, effects: outcome.effects ++ effects}
  end

  def connected(transition, _node), do: transition

  @doc "Tells the agents about changed settings. Turning updates on needs no refresh here: agents ask for it."
  @spec settings_changed(State.t(), State.t()) :: {State.t(), [Effects.effect()]}
  def settings_changed(%State{settings: settings} = state, %State{settings: settings}), do: {state, []}

  def settings_changed(%State{settings: %Storage.Settings{}} = state, %State{settings: %Storage.Settings{}} = previous) do
    if wanted(state) == wanted(previous) do
      {state, []}
    else
      {state, effects} =
        state.cluster.storage
        |> Storage.Nodes.list()
        |> Enum.reduce({state, []}, fn node, {state, effects} ->
          {state, node_effects} = apply_to(state, node)
          {state, effects ++ node_effects}
        end)

      {state, effects ++ Effects.broadcasts([:nodes])}
    end
  end

  def settings_changed(%State{} = state, %State{}), do: {state, []}

  @spec status(State.t(), String.t()) :: Domain.Node.live_updates()
  def status(%State{cluster: %{storage: storage}}, node) do
    case Storage.Nodes.get(storage, node) do
      %Domain.Node{live_updates: status} -> status
      nil -> :off
    end
  end

  @spec put_status(State.t(), String.t(), Domain.Node.live_updates()) :: State.t()
  def put_status(%State{cluster: %{storage: storage} = cluster} = state, node, status) do
    case Storage.Nodes.get(storage, node) do
      %Domain.Node{} = data ->
        %{state | cluster: %{cluster | storage: Storage.Nodes.set(storage, node, %{data | live_updates: status})}}

      nil ->
        state
    end
  end

  defp apply_to(state, node) do
    {enabled?, retrieve_resources?} = wanted(state)

    cond do
      not enabled? and not supported?(state, node) ->
        {put_status(state, node, :off), []}

      not supported?(state, node) ->
        {put_status(state, node, :unsupported), []}

      true ->
        {put_status(state, node, next_status(enabled?, status(state, node))),
         [{:watch_docker, node, enabled?, retrieve_resources?}]}
    end
  end

  # An agent that already follows events only reports a change of its status.
  defp next_status(false, _status), do: :off
  defp next_status(true, status) when status in [:live, :down], do: status
  defp next_status(true, _status), do: :starting

  defp wanted(state) do
    settings = Storage.Settings.get(state.settings)
    {settings.live_updates, settings.container_resources}
  end

  defp supported?(%State{cluster: %{storage: storage}}, node),
    do: match?(%Domain.Node{metadata: %{"docker_events" => true}}, Storage.Nodes.get(storage, node))
end
