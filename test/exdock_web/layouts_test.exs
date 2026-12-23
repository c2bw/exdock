defmodule ExdockWeb.LayoutsTest do
  use ExdockWeb.LiveCase

  test "owns the Phoenix 1.8 flash group boundary" do
    assert function_exported?(ExdockWeb.Layouts, :flash_group, 1)
    refute function_exported?(ExdockWeb.CoreComponents, :flash_group, 1)
  end

  # Page Up/Down, Home, and End act on the document unless a nested scroller has
  # focus, and closing a modal unlocks the body.
  test "scrolls operational pages with the document", %{conn: conn} do
    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    assert Enum.count(LazyHTML.query(document, "body")) == 1
    assert Enum.empty?(LazyHTML.query(document, "body.overflow-hidden"))

    {:ok, view, _html} = live(conn, ~p"/")

    assert has_element?(view, "#homepage-index main")
    refute has_element?(view, "#homepage-index main.overflow-y-auto")
    refute has_element?(view, "#homepage-index.h-screen")
  end
end
