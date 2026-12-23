defmodule ExdockWeb.KeepDraftTest do
  use ExUnit.Case, async: true

  import Phoenix.Component
  import Phoenix.LiveViewTest

  alias ExdockWeb.CoreComponents

  test "ignores live updates under an id that only changes with the saved value" do
    assert wrapper_id("https://a.example") == wrapper_id("https://a.example")
    refute wrapper_id("https://a.example") == wrapper_id("https://b.example")
  end

  defp wrapper_id(saved) do
    assigns = %{saved: saved}

    html =
      rendered_to_string(~H"""
      <CoreComponents.keep_draft id="address" saved={@saved}><input name="val" /></CoreComponents.keep_draft>
      """)

    [id] =
      html
      |> LazyHTML.from_fragment()
      |> LazyHTML.filter("div[id^='address-'][phx-update='ignore']")
      |> LazyHTML.attribute("id")

    id
  end
end
