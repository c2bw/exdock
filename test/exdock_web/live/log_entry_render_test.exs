defmodule ExdockWeb.LogEntryRenderTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias ExdockWeb.PageLive.Log.Entry
  alias ExdockWeb.PageLive.LogModal.Entry, as: ModalEntry
  alias ExdockWeb.PageLive.LogModal.Timeline
  alias Exdock.Server.Logging.Log

  @start_time ~U[2026-01-01 10:00:00.000Z]

  @events [
    {:container_status, {"node-a", "api", :unknown, :updated}},
    {:registry_fetch, 2},
    {:releases_fetch, %{repos_count: 2, new_releases_count: 1}},
    {:node_refresh,
     %{
       nodes: ["node-a"],
       containers: %{
         "node-a" => [
           {"new", {:new, true}},
           {"gone", {:ok, :vanished}},
           {"started", {:ok, true}},
           {"stopped", {:ok, false}},
           {"failed", {:error, :timeout}}
         ]
       }
     }},
    {:container_recreate, {:mass, {2, ["api", "worker"], true}}},
    {:container_restart, {"node-a", "api"}},
    {:stack_deploy,
     %{
       node: "node-a",
       project: "web",
       image_changes: [%{"service" => "app", "to_image" => "app:1", "from_id" => "sha256:aaa", "to_id" => "sha256:bbb"}]
     }},
    {:stack_remove, %{node: "node-a", project: "web", image_changes: []}},
    {:node_connected, "node-a"},
    {:limited_entries, nil},
    {:no_log, nil}
  ]

  test "compact log entries render every presentation family" do
    for {{message_id, message_data}, index} <- Enum.with_index(@events) do
      html =
        render_component(&Entry.render/1, %{
          id: "compact-#{index}",
          entry_data: %{status: :finished},
          message_id: message_id,
          message_data: message_data
        })

      assert html =~ "<tr"
    end

    assert render_compact(:node_disconnected, "node-a", nil) =~ "node-a"
  end

  test "detailed log entries render timing, automation, and expanded changes" do
    for {{message_id, message_data}, index} <- Enum.with_index(@events) do
      html =
        render_detailed(message_id, message_data,
          id: "detail-#{index}",
          entry_data: %{status: :errored},
          end_time: ~U[2026-01-01 10:00:01.250Z],
          is_automated: true
        )

      assert html =~ "detail-#{index}"
      assert html =~ "1.25s"
      assert html =~ "Automated"
      assert html =~ "data-problem"
    end

    html = render_detailed(:node_refresh, %{nodes: ["node-a"], containers: %{"node-a" => [{"api", {:before, :updated}}]}})
    assert html =~ "node-a"
  end

  test "neighbouring container changes render as one item" do
    logs =
      for name <- ["api", "worker"] do
        %Log{id: name, message_id: :container_status, message_data: {"node-a", name, :unknown, :updated}, start_time: @start_time}
      end

    [item] = logs |> Timeline.entries() |> Timeline.items(Timeline.no_filters())
    html = render_component(&ModalEntry.render/1, %{id: "changes", item: item})

    assert html =~ "2 container status changes"
    assert html =~ "api"
    assert html =~ "worker"
  end

  defp render_compact(message_id, message_data, entry_data) do
    render_component(&Entry.render/1, %{
      id: "compact-extra",
      entry_data: entry_data,
      message_id: message_id,
      message_data: message_data
    })
  end

  defp render_detailed(message_id, message_data, fields \\ []) do
    log =
      struct!(%Log{id: "detail-extra", message_id: message_id, message_data: message_data, start_time: @start_time}, fields)

    [item] = [log] |> Timeline.entries() |> Timeline.items(Timeline.no_filters())
    render_component(&ModalEntry.render/1, %{id: item.id, item: item})
  end
end
