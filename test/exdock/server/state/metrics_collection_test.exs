defmodule Exdock.Server.State.MetricsCollectionTest do
  use ExUnit.Case, async: true

  alias Exdock.Domain.{Node, UserSettings}
  alias Exdock.Server.State
  alias Exdock.Server.State.Change.Outcome
  alias Exdock.Server.State.{MetricsCollection, Storage}

  test "tells a capable agent when it connects and leaves an old one alone" do
    assert connect(state(true, true)) == [{:collect_stats, "node", true, 10}]
    assert connect(state(true, false)) == [{:collect_stats, "node", false, 10}]
    assert connect(state(false, true)) == []
  end

  test "only a change of this setting reaches the agents" do
    off = state(true, false)
    on = change(off, :container_metrics, true)
    assert {^on, [{:collect_stats, "node", true, 10} | _]} = MetricsCollection.settings_changed(on, off)
    assert {_off, [{:collect_stats, "node", false, 10} | _]} = MetricsCollection.settings_changed(off, on)
    assert {_state, []} = MetricsCollection.settings_changed(change(on, :gitops_enabled, false), on)
  end

  test "is off by default" do
    refute UserSettings.default().container_metrics
  end

  defp connect(state) do
    %Outcome{effects: effects} = MetricsCollection.connected(Outcome.new(state, []), "node")
    effects
  end

  defp state(supported?, enabled?) do
    node = Node.put_metadata(Node.default("node"), %{"container_stats" => supported?})
    storage = Storage.Nodes.set(Storage.Cluster.new().storage, "node", node)
    change(%State{cluster: %Storage.Cluster{storage: storage}}, :container_metrics, enabled?)
  end

  defp change(state, key, value) do
    settings = if state.settings, do: Storage.Settings.get(state.settings), else: UserSettings.default()
    settings = Map.put(settings, key, value)
    %{state | settings: %Storage.Settings{user: %{settings.user => settings}}}
  end
end
