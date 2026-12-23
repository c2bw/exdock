defmodule ExdockWeb.LogModalTest do
  use ExdockWeb.LiveCase

  import Phoenix.LiveViewTest

  alias ExdockWeb.LogModalHarness

  test "streams visible detailed log entries", %{conn: conn} do
    {:ok, view, _html} = live_isolated(conn, LogModalHarness)

    assert has_element?(view, "#log-modal-entries[phx-update='stream']")
    assert has_element?(view, "#log_entries-visible-log")
    refute has_element?(view, "#log_entries-hidden-log")
  end

  test "narrows the timeline to problems or one node", %{conn: conn} do
    {:ok, view, _html} = live_isolated(conn, LogModalHarness)

    view |> element("#log-filter-node-form") |> render_change(%{"node" => "node-c"})
    refute has_element?(view, "#log_entries-visible-log")
    assert has_element?(view, "#log_entries-node-down[data-problem]")

    view |> element("#log-filter-node-form") |> render_change(%{"node" => ""})
    assert has_element?(view, "#log_entries-visible-log")

    view |> element("#log-filter-problems") |> render_click()
    assert has_element?(view, "#log-filter-problems[aria-pressed='true']")
    refute has_element?(view, "#log_entries-visible-log")
    assert has_element?(view, "#log_entries-node-down")

    view |> element("#log-filter-node-form") |> render_change(%{"node" => "node-a"})
    assert has_element?(view, "#log-modal-empty")
  end

  # LiveView blurs a focused select whose options differ from the server's, which
  # closes the open dropdown. The browser marks the prompt, so the server must too.
  test "marks the current node choice, including the prompt", %{conn: conn} do
    {:ok, view, _html} = live_isolated(conn, LogModalHarness)

    assert has_element?(view, "#log-filter-node option[value=''][selected]")

    view |> element("#log-filter-node-form") |> render_change(%{"node" => "node-c"})
    refute has_element?(view, "#log-filter-node option[value=''][selected]")
    assert has_element?(view, "#log-filter-node option[value='node-c'][selected]")
  end
end
