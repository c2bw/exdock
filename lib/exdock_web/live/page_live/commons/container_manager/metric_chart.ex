defmodule ExdockWeb.Commons.ContainerManager.MetricChart do
  @moduledoc """
  One metric over time, drawn as SVG on the server.

  The hook `MetricChart` only adds the readout under the pointer or the arrow keys.
  """

  use Phoenix.Component

  alias Exdock.Datetime

  @width 1_000
  @height 100
  @byte_units [{1.0e12, "TB"}, {1.0e9, "GB"}, {1.0e6, "MB"}, {1.0e3, "KB"}, {1, "B"}]

  attr :id, :string, required: true
  attr :field, :map, required: true
  attr :points, :list, required: true
  attr :from, DateTime, required: true
  attr :to, DateTime, required: true
  attr :step_us, :integer, required: true

  def render(assigns) do
    %{points: points, field: %{unit: unit}, from: from, to: to} = assigns
    top = points |> Enum.map(&elem(&1, 1)) |> Enum.max(fn -> 0 end) |> nice_top(unit)
    scale = scale(from, to, top)
    clock = if DateTime.diff(to, from) > 86_400, do: "%d %b", else: "%H:%M"

    assigns =
      assigns
      |> assign(:lines, points |> stretches(assigns.step_us) |> Enum.map(&line(&1, scale)))
      |> assign(:readout, readout(points, scale, unit, from, to))
      |> assign(:summary, summary(points, unit))
      |> assign(:y_labels, Enum.map([top, top / 2, 0], &format(&1, unit)))
      |> assign(:x_labels, Enum.map([0, 1, 2], &label_time(DateTime.add(from, div(DateTime.diff(to, from) * &1, 2)), clock)))
      |> assign(width: @width, height: @height)

    ~H"""
    <figure id={@id} class="metric-chart modal-card" aria-labelledby={@id <> "-title"}>
      <figcaption class="flex items-start justify-between gap-3">
        <div class="min-w-0">
          <p id={@id <> "-title"} class="text-xs font-semibold text-high-visibility">{@field.label}</p>
          <p class="truncate text-xs text-low-visibility">{@field.detail}</p>
        </div>
        <div :if={@summary} class="shrink-0 text-right">
          <p data-role="latest" class="font-mono text-sm font-semibold text-high-visibility">{@summary.latest}</p>
          <p class="font-mono text-xs text-low-visibility">avg {@summary.average} · peak {@summary.peak}</p>
        </div>
      </figcaption>

      <p :if={@points == []} class="grid flex-1 place-items-center text-xs text-low-visibility">No data</p>

      <div :if={@points != []} class="metric-chart-body">
        <div class="metric-chart-y" aria-hidden="true"><span :for={label <- @y_labels}>{label}</span></div>
        <div
          id={@id <> "-plot"}
          class="metric-chart-plot"
          phx-hook="MetricChart"
          data-points={@readout}
          tabindex="0"
          role="img"
          aria-label={"#{@field.label}: now #{@summary.latest}, average #{@summary.average}, peak #{@summary.peak}. Use the arrow keys to read values."}
        >
          <svg viewBox={"0 0 #{@width} #{@height}"} preserveAspectRatio="none" aria-hidden="true">
            <line :for={y <- [0, 50, 100]} x1="0" x2={@width} y1={y} y2={y} class="metric-chart-grid" />
            <%= for %{line: line, area: area} <- @lines do %>
              <path d={area} class="metric-chart-area" />
              <path d={line} class="metric-chart-line" />
            <% end %>
          </svg>
          <div id={@id <> "-readout"} phx-update="ignore" class="metric-chart-readout" hidden>
            <span data-role="crosshair"></span>
            <span data-role="dot"></span>
            <p data-role="tooltip" aria-live="polite"><strong></strong><span></span><span></span></p>
          </div>
        </div>
        <div class="metric-chart-x" aria-hidden="true"><span :for={label <- @x_labels}>{label}</span></div>
      </div>
    </figure>
    """
  end

  # No line is drawn over a time without measurements.
  defp stretches(points, step_us) do
    Enum.chunk_while(
      points,
      [],
      fn
        {time, _, _} = point, [{previous, _, _} | _] = stretch when time - previous > 3 * step_us ->
          {:cont, Enum.reverse(stretch), [point]}

        point, stretch ->
          {:cont, [point | stretch]}
      end,
      fn
        [] -> {:cont, []}
        stretch -> {:cont, Enum.reverse(stretch), []}
      end
    )
  end

  defp line(points, scale) do
    [{first, _} | _] = coordinates = Enum.map(points, scale)
    {last, last_y} = List.last(coordinates)
    path = Enum.map_join(coordinates, "L", fn {x, y} -> "#{x} #{y}" end)

    # A single point has no length, but round line ends make it a dot.
    line = if first == last, do: "M#{path}L#{last} #{last_y}", else: "M#{path}"
    %{line: line, area: "M#{first} #{@height}L#{path}L#{last} #{@height}Z"}
  end

  defp scale(from, to, top) do
    start = DateTime.to_unix(from, :microsecond)
    length = DateTime.to_unix(to, :microsecond) - start

    fn {time, value, _peak} ->
      x = (time - start) / length * @width
      {x |> max(0.0) |> min(@width * 1.0) |> Float.round(1), Float.round(@height - value / top * @height, 1)}
    end
  end

  defp readout(points, scale, unit, from, to) do
    clock = if DateTime.diff(to, from) > 86_400, do: "%d %b %H:%M", else: "%H:%M:%S"

    points
    |> Enum.map(fn {time, value, peak} = point ->
      {x, y} = scale.(point)
      [x, y, format(value, unit), format(peak, unit), time |> DateTime.from_unix!(:microsecond) |> label_time(clock)]
    end)
    |> Jason.encode!()
  end

  defp summary([], _unit), do: nil

  defp summary(points, unit) do
    {_time, latest, _peak} = List.last(points)
    average = Enum.sum_by(points, &elem(&1, 1)) / length(points)
    peak = points |> Enum.map(&elem(&1, 2)) |> Enum.max()
    %{latest: format(latest, unit), average: format(average, unit), peak: format(peak, unit)}
  end

  # The next round number, of which the half is round as well.
  defp nice_top(highest, :count), do: nice_top(max(highest, 2))
  defp nice_top(highest, :bytes), do: nice_top(max(highest, 1_000))
  defp nice_top(highest, :bytes_per_second), do: nice_top(max(highest, 1_000))
  defp nice_top(highest, :percent), do: nice_top(max(highest, 1))
  defp nice_top(highest, :nanocores), do: nice_top(max(highest, 1.0e7))
  defp nice_top(highest, :nanoseconds_per_second), do: nice_top(max(highest, 1.0e6))

  defp nice_top(highest) do
    magnitude = :math.pow(10, floor(:math.log10(highest)))
    Enum.find([1, 2, 4, 6, 8, 10], 10, &(&1 * magnitude >= highest * 0.999999)) * magnitude
  end

  defp label_time(time, format), do: time |> Datetime.utc_to_timezone() |> Calendar.strftime(format)

  defp format(value, :percent), do: "#{number(value)}%"
  defp format(value, :nanocores), do: "#{number(value / 1.0e9)} cores"
  defp format(value, :nanoseconds_per_second), do: "#{number(value / 1.0e6)} ms/s"
  defp format(value, :count), do: number(value)
  defp format(value, :bytes_per_second), do: format(value, :bytes) <> "/s"

  # `Exdock.Size` shows 1000 MB where an axis needs 1 GB.
  defp format(value, :bytes) do
    {size, unit} = Enum.find(@byte_units, List.last(@byte_units), fn {size, _unit} -> value >= size end)
    "#{number(value / size)} #{unit}"
  end

  defp number(value) when value == 0, do: "0"
  defp number(value) when value >= 100, do: "#{round(value)}"

  defp number(value) do
    decimals = Enum.find_value([{1, 3}, {10, 2}], 1, fn {limit, decimals} -> value < limit && decimals end)
    rounded = Float.round(value * 1.0, decimals)
    if rounded == trunc(rounded), do: "#{trunc(rounded)}", else: "#{rounded}"
  end
end
