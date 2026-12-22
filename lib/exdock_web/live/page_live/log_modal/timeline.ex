defmodule ExdockWeb.PageLive.LogModal.Timeline do
  @moduledoc """
  Turns the log history into the filtered items of the detailed log.

  Container status changes arrive as one entry per container, so neighbouring
  ones are folded into a single `:changes` item. Every other entry is an item of
  its own.
  """

  alias ExdockWeb.PageLive.Log.EntryViewModel

  @type entry :: %{log: map(), view: EntryViewModel.t()}
  @type item :: %{id: String.t(), kind: :entry | :changes, entries: [entry(), ...]}
  @type filters :: %{node: String.t() | nil, problems?: boolean()}

  @image_states [:unknown, :outdated, :updated, :new_container]

  @spec no_filters() :: filters()
  def no_filters, do: %{node: nil, problems?: false}

  @spec entries([map()]) :: [entry()]
  def entries(logs) do
    for log <- logs, not log.hidden do
      %{log: log, view: EntryViewModel.build(log.message_id, log.message_data)}
    end
  end

  @spec nodes([entry()]) :: [String.t()]
  def nodes(entries), do: entries |> Enum.flat_map(&entry_nodes/1) |> Enum.uniq() |> Enum.sort()

  @spec items([entry()], filters()) :: [item()]
  def items(entries, filters) do
    entries
    |> Enum.filter(&(matches_node?(&1, filters.node) and (not filters.problems? or problem?(&1))))
    |> Enum.chunk_by(&chunk_key/1)
    |> Enum.map(&item/1)
  end

  @doc "Failed jobs, containers that report an error, and nodes that went away."
  @spec problem?(entry()) :: boolean()
  def problem?(%{log: %{entry_data: %{status: :errored}}}), do: true
  def problem?(%{log: %{message_id: :node_disconnected}}), do: true
  def problem?(%{view: %{kind: :container_status, new_status: status}}), do: status not in @image_states
  def problem?(%{view: %{kind: :node_refresh, counts: %{errored: count}}}), do: count > 0
  def problem?(_entry), do: false

  defp matches_node?(_entry, nil), do: true
  defp matches_node?(entry, node), do: node in entry_nodes(entry)

  defp entry_nodes(%{view: %{nodes: nodes}}), do: nodes
  defp entry_nodes(%{view: %{node: node}}), do: [to_string(node)]
  defp entry_nodes(_entry), do: []

  defp chunk_key(%{view: %{kind: :container_status}}), do: :changes
  defp chunk_key(%{log: %{id: id}}), do: {:entry, id}

  # New changes are prepended, so the oldest entry gives a stable id.
  defp item([%{view: %{kind: :container_status}}, _next | _rest] = entries),
    do: %{id: List.last(entries).log.id, kind: :changes, entries: entries}

  defp item([%{log: %{id: id}}] = entries), do: %{id: id, kind: :entry, entries: entries}
end
