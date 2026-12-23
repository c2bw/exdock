defmodule ExdockWeb.LogTimelineTest do
  use ExUnit.Case, async: true

  alias Exdock.Server.Logging.Log
  alias ExdockWeb.PageLive.LogModal.Timeline

  @all Timeline.no_filters()

  test "folds neighbouring container changes and keeps other entries apart" do
    entries =
      Timeline.entries([
        change("3", "node-a", :updated),
        change("2", "node-b", :outdated),
        log("1", :node_connected, "node-a"),
        change("0", "node-a", :unknown)
      ])

    assert [
             %{id: "2", kind: :changes, entries: [_, _]},
             %{id: "1", kind: :entry},
             %{id: "0", kind: :entry}
           ] = Timeline.items(entries, @all)

    assert Timeline.nodes(entries) == ["node-a", "node-b"]
  end

  test "filters by node before folding" do
    entries = Timeline.entries([change("2", "node-a", :updated), change("1", "node-b", :updated)])

    assert [%{id: "2", kind: :entry}] = Timeline.items(entries, %{@all | node: "node-a"})
  end

  test "problems are failed jobs, lost nodes, and containers that report an error" do
    entries =
      Timeline.entries([
        %{log("4", :container_restart, {"node-a", "api"}) | entry_data: %{job_id: "j", status: :errored}},
        log("3", :node_disconnected, "node-a"),
        log("2", :node_refresh, %{nodes: ["node-a"], containers: %{"node-a" => [{"api", {:error, :timeout}}]}}),
        change("1", "node-a", :manifest_unknown),
        change("0", "node-a", :outdated)
      ])

    assert entries |> Timeline.items(%{@all | problems?: true}) |> Enum.map(& &1.id) == ~w(4 3 2 1)
  end

  defp change(id, node, status), do: log(id, :container_status, {node, "app-#{id}", :unknown, status})

  defp log(id, message_id, data),
    do: %Log{id: id, message_id: message_id, message_data: data, start_time: ~U[2026-01-01 00:00:00Z]}
end
