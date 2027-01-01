defmodule Exdock.Server.State.OfflineNodesTest do
  use Exdock.DataCase, async: false

  alias Exdock.Domain.Node
  alias Exdock.Runtime.Mutation
  alias Exdock.Server.State
  alias Exdock.Server.State.Storage.Cluster
  alias Exdock.Server.State.Storage.Persistence.Node, as: NodePersistence

  @metadata %{"platform" => "linux/amd64"}
  @last_seen ~U[2026-06-01 10:00:00Z]

  setup do
    :ok = "nas" |> Node.default() |> Node.set_fetched_at(@last_seen) |> NodePersistence.insert()
    %{state: State.create()}
  end

  test "a known node is offline until its agent connects after a start", %{state: state} do
    assert %{"nas" => %{last_seen: @last_seen, since: %DateTime{}}} = offline(state)
    assert state |> State.nodeup("nas", @metadata) |> Map.fetch!(:state) |> offline() == %{}
  end

  test "a node that disconnects is offline, and was seen just now", %{state: state} do
    %{state: state} = State.nodeup(state, "nas", @metadata)
    {state, effects} = State.nodedown(state, "nas")
    assert %{"nas" => %{last_seen: seen, since: seen}} = offline(state)
    assert DateTime.diff(DateTime.utc_now(), seen) < 60
    assert {:broadcast_projection, :cluster_info} in effects
  end

  test "a node that was never connected cannot go offline", %{state: state} do
    {state, _effects} = State.nodedown(state, "stranger")
    refute Map.has_key?(offline(state), "stranger")
  end

  test "a forgotten node stays away after a restart, but keeps its settings", %{state: state} do
    {:ok, _settings} = NodePersistence.insert_settings(Node.Settings.new("https://nas.example"), "nas")
    {:ok, mutation} = Mutation.forget_node("nas")
    assert {:ok, state} = State.Change.commit(state, mutation)
    assert offline(state) == %{}
    assert offline(State.create()) == %{}
    assert NodePersistence.load_settings("nas").web_ui == "https://nas.example"
  end

  @tag :capture_log
  test "a connected node cannot be forgotten", %{state: state} do
    %{state: state} = State.nodeup(state, "nas", @metadata)
    {:ok, mutation} = Mutation.forget_node("nas")
    assert {:error, :node_connected, ^state} = State.Change.commit(state, mutation)
    assert NodePersistence.known?("nas")
  end

  defp offline(state), do: Cluster.info(state).offline
end
