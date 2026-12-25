defmodule Exdock.Server.State.ClientMessages.DockerChange do
  @moduledoc """
  Applies what an agent reports from the event stream of its Docker Engine.

  A change is saved and published like a node refresh, but it replaces only the
  containers and images it names.
  """

  alias Exdock.Protocol.Messages
  alias Exdock.Runtime.Command
  alias Exdock.Runtime.DomainCatalog
  alias Exdock.Server.State
  alias Exdock.Server.State.{ContainerStatus, Effects, LiveUpdates}
  alias Exdock.Server.State.ClientMessages.NodeRefresh.Prepared
  alias Exdock.Server.State.Effects.Plan, as: EffectPlan
  alias Exdock.Server.State.Storage.Cluster.SnapshotCommit

  @retry_after_failure_ms 5_000

  @spec reduce(State.t(), Messages.DockerChange.t(), DateTime.t()) ::
          {State.t(), [Effects.effect()]} | Prepared.t()
  def reduce(%State{} = state, %Messages.DockerChange{node: node, status: status} = message, %DateTime{} = occurred_at) do
    reduce(state, message, LiveUpdates.status(state, node), status, occurred_at)
  end

  # The agent sent this before it learned that updates were turned off.
  defp reduce(state, _message, current, _status, _occurred_at) when current in [:off, :unsupported], do: {state, []}

  defp reduce(state, %{node: node}, _current, :live, _occurred_at) do
    {effects_state, effects} = put_status(state, node, :live)
    # Everything that happened before the agent began to listen
    {effects_state, effects ++ [refresh(node)]}
  end

  defp reduce(state, %{node: node}, _current, :down, _occurred_at) do
    {state, effects} = put_status(state, node, :down)
    {state, [{:log, :warning, "Node [#{node}] lost its Docker event stream and tries again"} | effects]}
  end

  defp reduce(state, %{node: node}, _current, :resync, _occurred_at), do: {state, [refresh(node)]}

  defp reduce(state, %{node: node} = message, _current, :change, occurred_at) do
    commit = SnapshotCommit.prepare_change(state.cluster, message, state.tags, occurred_at)
    updated_state = State.bump_revision(%{state | cluster: commit.projection})

    effects =
      EffectPlan.new(
        status_changes: state |> ContainerStatus.transitions(updated_state) |> Enum.map(&{:container_status, &1}),
        publications: Effects.broadcasts(DomainCatalog.cluster_snapshot_domains()),
        follow_ups: [{:node_changed, node}]
      )

    %Prepared{
      previous_state: state,
      updated_state: updated_state,
      snapshot_commit: commit,
      success_effects: EffectPlan.effects(effects),
      failure_effects: fn reason ->
        [
          {:log, :error, "Failed to save changes of node [#{node}]: #{inspect(reason)}"},
          {:server_command, Command.Cluster.refresh_node(node, :no), delay: @retry_after_failure_ms}
        ]
      end
    }
  end

  defp put_status(state, node, status) do
    {state |> LiveUpdates.put_status(node, status) |> State.bump_revision(), Effects.broadcasts([:nodes])}
  end

  defp refresh(node), do: {:server_command, Command.Cluster.refresh_node(node, :no), []}
end
