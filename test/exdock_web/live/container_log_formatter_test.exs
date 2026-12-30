defmodule ExdockWeb.Commons.ContainerManager.LogFormatterTest do
  use ExUnit.Case, async: true

  alias ExdockWeb.Commons.ContainerManager.LogFormatter

  test "escapes HTML from container output" do
    html =
      ~s|<img src=x onerror="alert(1)"><script>alert(2)</script>&|
      |> LogFormatter.format()
      |> Phoenix.HTML.safe_to_string()

    assert html =~ ~s|&lt;img src=x onerror=&quot;alert(1)&quot;&gt;|
    assert html =~ "&lt;script&gt;alert(2)&lt;/script&gt;"
    assert html =~ "&amp;"
    refute html =~ "<img"
    refute html =~ "<script"
  end

  test "adds controlled markup for supported ANSI colors after escaping text" do
    html =
      "\e[31merror <b>unsafe</b>\e[0m"
      |> LogFormatter.format()
      |> Phoenix.HTML.safe_to_string()

    assert html == ~s|<span style="color:red">error &lt;b&gt;unsafe&lt;/b&gt;</span>|
  end

  test "removes unsupported ANSI control codes" do
    html =
      "before\e[999mafter"
      |> LogFormatter.format()
      |> Phoenix.HTML.safe_to_string()

    assert html == "beforeafter"
  end

  describe "escape sequences" do
    for {name, text, html} <- [
          {"with several codes", "\e[1;31mERROR\e[0m x", ~s|<span style="font-weight:bold;color:red">ERROR</span> x|},
          {"that reset without a color", "\e[22mok\e[0m \e[mdone", "ok done"},
          {"that end one style", "\e[1;31ma\e[39mb\e[22mc",
           ~s|<span style="font-weight:bold;color:red">a</span><span style="font-weight:bold">b</span>c|},
          {"that replace a color", "\e[31ma\e[32mb", ~s|<span style="color:red">a</span><span style="color:green">b</span>|},
          {"that are never reset", "\e[41mred", ~s|<span style="background-color:red">red</span>|},
          {"with several decorations", "\e[4;9mold", ~s|<span style="text-decoration:underline line-through">old</span>|},
          {"with one of 256 colors", "\e[38;5;208ma\e[48;5;9mb\e[0m\e[38;5;244mc",
           ~s|<span style="color:rgb(255,135,0)">a</span>| <>
             ~s|<span style="color:rgb(255,135,0);background-color:red">b</span>| <>
             ~s|<span style="color:rgb(128,128,128)">c</span>|},
          {"with an RGB color", "\e[1;38;2;1;2;3;4ma",
           ~s|<span style="font-weight:bold;color:rgb(1,2,3);text-decoration:underline">a</span>|},
          {"with colons", "\e[38:2::1:2:3ma\e[38:5:1mb",
           ~s|<span style="color:rgb(1,2,3)">a</span><span style="color:red">b</span>|},
          {"with an impossible color", "\e[38;5;999ma\e[38;2;1mb\e[48;2;1;2;300mc", "abc"},
          {"that move the cursor", "\e[2K\e[1Gline\e[?25l", "line"},
          {"that set a title or link", "\e]0;title\aa\e]8;;http://x\e\\b\e(Bc", "abc"},
          {"that are cut off", "text\e[", "text["}
        ] do
      @text text
      @html html
      test name do
        assert @text |> LogFormatter.format() |> Phoenix.HTML.safe_to_string() == @html
      end
    end
  end

  # One such byte would make the whole page update impossible to encode.
  test "replaces bytes that are not UTF-8" do
    html = <<"a", 255, "\e[31mé", 0xC3>> |> LogFormatter.format() |> Phoenix.HTML.safe_to_string()
    assert html == ~s|a�<span style="color:red">é�</span>|
  end
end
