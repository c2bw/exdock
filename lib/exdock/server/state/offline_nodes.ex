defmodule Exdock.Server.State.OfflineNodes do
  @moduledoc """
  Remembers which known nodes have no connected agent.

  The cluster only holds connected nodes. Without this list, a node that goes
  offline would disappear, and the rest of the cluster would look complete.
  `last_seen` is the last sign of life. `since` is when Exdock began to wait for
  the agent, which after a start of the server is much later.
  """

  alias Exdock.Database
  alias Exdock.Server.State

  @type entry :: %{last_seen: DateTime.t(), since: DateTime.t()}
  @type t :: %{optional(String.t()) => entry()}

  @doc "Every saved node, because no agent is connected when the server starts."
  @spec load(DateTime.t()) :: t()
  def load(%DateTime{} = now),
    do: Map.new(Database.Nodes.load_all(), &{&1.node, %{last_seen: &1.fetched_at, since: now}})

  @spec connected(State.t(), String.t()) :: State.t()
  def connected(%State{} = state, node), do: %{state | offline: Map.delete(state.offline, node)}

  @spec disconnected(State.t(), String.t(), DateTime.t()) :: State.t()
  def disconnected(%State{} = state, node, %DateTime{} = now),
    do: %{state | offline: Map.put(state.offline, node, %{last_seen: now, since: now})}
end
