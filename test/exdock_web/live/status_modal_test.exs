defmodule ExdockWeb.StatusModalTest do
  use ExdockWeb.LiveCase

  import Phoenix.LiveViewTest

  alias ExdockWeb.StatusModalTest.StatusModalHarness

  test "clear-errors control emits the shared command event", %{conn: conn} do
    {:ok, view, _html} = live_isolated(conn, StatusModalHarness)

    assert has_element?(view, "#clear-status-errors")
    assert has_element?(view, "#status-modal", "Waiting for data")
    assert has_element?(view, "#status-modal [data-state='error']", "node-a failed")
    assert has_element?(view, "#status-modal", "1 of 2 images")
    assert has_element?(view, "#status-modal progress[value='1'][max='2']")
    assert has_element?(view, "#status-modal", "Recreating")
    assert has_element?(view, "#status-modal li[data-state='warning']", "warned-app-exdock-old-123")

    assert has_element?(view, "#status-modal-problems li", "fixture error")

    view
    |> element("#clear-status-errors")
    |> render_click()

    assert has_element?(view, "#last-status-event", "clear_errors")
  end
end
