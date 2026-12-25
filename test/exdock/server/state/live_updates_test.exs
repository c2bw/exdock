defmodule Exdock.Server.State.LiveUpdatesTest do
  use ExUnit.Case, async: true

  alias Exdock.Domain.{Node, UserSettings}
  alias Exdock.Server.State
  alias Exdock.Server.State.{LiveUpdates, Storage}
  alias Exdock.Server.State.Change.Outcome

  test "asks a capable agent when it connects and marks an old one" do
    assert {:starting, [{:watch_docker, "node", true, false}]} = connect(state(true, true))
    assert {:off, [{:watch_docker, "node", false, false}]} = connect(state(true, false))
    assert {:unsupported, []} = connect(state(false, true))
    assert {:off, []} = connect(state(false, false))
  end

  test "a changed setting reaches every agent" do
    on = LiveUpdates.put_status(state(true, true), "node", :live)
    off = change(on, :live_updates, false)
    assert {off, [{:watch_docker, "node", false, false} | broadcasts]} = LiveUpdates.settings_changed(off, on)
    assert LiveUpdates.status(off, "node") == :off
    assert {:broadcast, :nodes, nil} in broadcasts

    assert {on, [{:watch_docker, "node", true, false} | _]} =
             LiveUpdates.settings_changed(change(off, :live_updates, true), off)

    assert LiveUpdates.status(on, "node") == :starting
  end

  test "container statistics reach a live agent without interrupting it" do
    live = LiveUpdates.put_status(state(true, true), "node", :live)

    assert {changed, [{:watch_docker, "node", true, true} | _]} =
             LiveUpdates.settings_changed(change(live, :container_resources, true), live)

    assert LiveUpdates.status(changed, "node") == :live
    assert {_state, []} = LiveUpdates.settings_changed(change(live, :gitops_enabled, false), live)
  end

  defp connect(state) do
    %Outcome{state: state, effects: effects} = LiveUpdates.connected(Outcome.new(state, []), "node")
    {LiveUpdates.status(state, "node"), effects}
  end

  defp state(supported?, enabled?) do
    node = Node.put_metadata(Node.default("node"), %{"docker_events" => supported?})
    storage = Storage.Nodes.set(Storage.Cluster.new().storage, "node", node)
    change(%State{cluster: %Storage.Cluster{storage: storage}}, :live_updates, enabled?)
  end

  defp change(state, key, value) do
    settings = if state.settings, do: Storage.Settings.get(state.settings), else: UserSettings.default()
    settings = Map.put(settings, key, value)
    %{state | settings: %Storage.Settings{user: %{settings.user => settings}}}
  end
end
