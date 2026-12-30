defmodule ExdockWeb.Commons.ContainerManager.LogFormatter do
  @moduledoc """
  Turns container output into safe HTML.

  Colors and text styles of ANSI escape sequences become spans. All other sequences
  only make sense in a terminal and are removed.
  """

  # A style sequence, which ends in "m", comes first. Then follow other control
  # sequences, titles and links, character sets, and what is left of a broken one.
  @escape ~r/\e\[[0-9;:]{0,100}m|\e\[[0-?]*[ -\/]*[@-~]|\e\][^\a\e]*(?:\a|\e\\)|\e[()*+][0-9A-Za-z]|\e/

  @colors ~w(black red green yellow blue magenta turquoise white)
  @bright_colors ["gray" | tl(@colors)]

  # In the order in which they are written.
  @properties [:"font-weight", :opacity, :"font-style", :color, :"background-color", :filter, :visibility, :"text-decoration"]

  @styles %{
    1 => {:"font-weight", "bold"},
    2 => {:opacity, "0.5"},
    3 => {:"font-style", "italic"},
    7 => {:filter, "invert(100%)"},
    8 => {:visibility, "hidden"}
  }
  @decorations %{4 => "underline", 5 => "blink", 9 => "line-through"}

  @resets %{
    22 => [:"font-weight", :opacity],
    23 => [:"font-style"],
    27 => [:filter],
    28 => [:visibility],
    39 => [:color],
    49 => [:"background-color"]
  }
  @decoration_resets %{24 => "underline", 25 => "blink", 29 => "line-through"}

  @spec format(String.t()) :: Phoenix.HTML.safe()
  def format(text) when is_binary(text) do
    # Containers can print any bytes, but a page update has to be valid UTF-8.
    {html, _style} =
      @escape
      |> Regex.split(String.replace_invalid(text), include_captures: true, trim: true)
      |> Enum.map_reduce(%{}, &part/2)

    Phoenix.HTML.raw(html)
  end

  defp part("\e[" <> rest, style) do
    if String.ends_with?(rest, "m") and not String.starts_with?(rest, ["<", "=", ">", "?"]),
      do: {"", rest |> String.trim_trailing("m") |> codes() |> apply_codes(style)},
      else: {"", style}
  end

  defp part("\e" <> _sequence, style), do: {"", style}

  defp part(text, style) do
    {:safe, escaped} = Phoenix.HTML.html_escape(text)
    {if(style == %{}, do: escaped, else: ["<span style=\"", css(style), "\">", escaped, "</span>"]), style}
  end

  defp css(style) do
    for(property <- @properties, value = style[property], do: "#{property}:#{value(value)}") |> Enum.join(";")
  end

  defp value(decorations) when is_list(decorations), do: Enum.join(decorations, " ")
  defp value(value), do: value

  # A code with its own parameters is a list. An empty code means 0.
  defp codes(parameters) do
    parameters
    |> String.split(";")
    |> Enum.map(fn parameter ->
      case parameter |> String.split(":") |> Enum.map(&number/1) do
        [code] -> code
        codes -> codes
      end
    end)
  end

  defp number(""), do: 0
  defp number(digits), do: String.to_integer(digits)

  defp apply_codes([], style), do: style
  defp apply_codes([0 | codes], _style), do: apply_codes(codes, %{})

  # 38 sets the color, 48 the background, and 58 the color of the underline, which is not shown.
  defp apply_codes([code, 5, number | codes], style) when code in [38, 48, 58],
    do: apply_codes(codes, put_color(style, code, palette(number)))

  defp apply_codes([code, 2, red, green, blue | codes], style) when code in [38, 48, 58],
    do: apply_codes(codes, put_color(style, code, rgb(red, green, blue)))

  # The rest belongs to an incomplete color.
  defp apply_codes([code | _codes], style) when code in [38, 48, 58], do: style

  defp apply_codes([[code, 5, number] | codes], style) when code in [38, 48, 58],
    do: apply_codes(codes, put_color(style, code, palette(number)))

  # There can be a color space before the three colors.
  defp apply_codes([[code, 2 | values] | codes], style) when code in [38, 48, 58] and length(values) in 3..4 do
    [red, green, blue] = Enum.take(values, -3)
    apply_codes(codes, put_color(style, code, rgb(red, green, blue)))
  end

  defp apply_codes([code | codes], style), do: apply_codes(codes, apply_code(code, style))

  defp apply_code(code, style) when is_map_key(@styles, code) do
    {property, value} = @styles[code]
    Map.put(style, property, value)
  end

  defp apply_code(code, style) when is_map_key(@decorations, code) do
    decoration = @decorations[code]
    Map.update(style, :"text-decoration", [decoration], &((&1 -- [decoration]) ++ [decoration]))
  end

  defp apply_code(code, style) when is_map_key(@resets, code), do: Map.drop(style, @resets[code])

  defp apply_code(code, style) when is_map_key(@decoration_resets, code) do
    case Map.get(style, :"text-decoration", []) -- [@decoration_resets[code]] do
      [] -> Map.delete(style, :"text-decoration")
      decorations -> Map.put(style, :"text-decoration", decorations)
    end
  end

  defp apply_code(code, style) when code in 30..37, do: put_color(style, 38, palette(code - 30))
  defp apply_code(code, style) when code in 40..47, do: put_color(style, 48, palette(code - 40))
  defp apply_code(code, style) when code in 90..97, do: put_color(style, 38, palette(code - 82))
  defp apply_code(code, style) when code in 100..107, do: put_color(style, 48, palette(code - 92))
  defp apply_code(_code, style), do: style

  defp put_color(style, _code, nil), do: style
  defp put_color(style, 38, color), do: Map.put(style, :color, color)
  defp put_color(style, 48, color), do: Map.put(style, :"background-color", color)
  defp put_color(style, 58, _color), do: style

  # 16 named colors, a cube with 6 steps for each of red, green, and blue, and 24 grays.
  defp palette(number) when number in 0..7, do: Enum.at(@colors, number)
  defp palette(number) when number in 8..15, do: Enum.at(@bright_colors, number - 8)

  defp palette(number) when number in 16..231 do
    number = number - 16
    rgb(cube(div(number, 36)), cube(number |> div(6) |> rem(6)), cube(rem(number, 6)))
  end

  defp palette(number) when number in 232..255, do: rgb(gray(number), gray(number), gray(number))
  defp palette(_number), do: nil

  defp cube(0), do: 0
  defp cube(step), do: 55 + 40 * step

  defp gray(number), do: 8 + 10 * (number - 232)

  defp rgb(red, green, blue) when red in 0..255 and green in 0..255 and blue in 0..255, do: "rgb(#{red},#{green},#{blue})"
  defp rgb(_red, _green, _blue), do: nil
end
