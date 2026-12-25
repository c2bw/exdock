defmodule ExdockWeb.Commons.ContainerManager.Metrics do
  @moduledoc "Metrics tab: charts of the stored history of a container."

  use ExdockWeb, :live_component

  alias Exdock.{Datetime, Metrics, ReadModel}
  alias ExdockWeb.Commons.ContainerManager.MetricChart

  @default_timeframe "1h"

  @impl true
  def mount(socket) do
    {:ok,
     assign(socket,
       active?: false,
       timeframe: @default_timeframe,
       view: :rate,
       timeframes: ReadModel.metrics_timeframes(),
       history: nil,
       collection: nil,
       loading?: false,
       failed?: false
     )}
  end

  # The history is only read while the tab is open, and again whenever it is opened.
  @impl true
  def update(assigns, socket) do
    opened? = assigns.active? and not socket.assigns.active?
    socket = assign(socket, assigns)
    {:ok, if(opened?, do: load(socket), else: socket)}
  end

  @impl true
  def handle_event("select_timeframe", %{"timeframe" => id}, socket) do
    if Enum.any?(socket.assigns.timeframes, &(&1.id == id)),
      do: {:noreply, socket |> assign(:timeframe, id) |> load()},
      else: {:noreply, socket}
  end

  # Both are in the history that was read.
  def handle_event("select_view", %{"view" => view}, socket) when view in ["rate", "total"],
    do: {:noreply, assign(socket, :view, if(view == "total", do: :total, else: :rate))}

  def handle_event("reload_metrics", _params, socket), do: {:noreply, load(socket)}

  defp load(socket) do
    %{nodename: node, container_name: container, timeframe: timeframe} = socket.assigns

    socket
    |> assign(:loading?, true)
    |> start_async(:history, fn -> read(node, container, timeframe) end)
  end

  defp read(node, container, timeframe) do
    result = ReadModel.container_metrics(node, container, timeframe)
    if empty?(result), do: {result, ReadModel.metrics_collection(node)}, else: {result, :on}
  end

  # The database is closed until something was stored in it.
  defp empty?({:ok, history}), do: Enum.all?(history.series, fn {_name, series} -> series.stretches == [] end)
  defp empty?({:error, :closed}), do: true
  defp empty?({:error, _reason}), do: false

  @impl true
  def handle_async(:history, {:ok, {result, collection}}, socket) do
    socket = assign(socket, loading?: false, failed?: false, collection: collection)

    case result do
      {:ok, history} -> {:noreply, assign(socket, :history, if(empty?(result), do: %{history | series: %{}}, else: history))}
      {:error, :closed} -> {:noreply, assign(socket, :history, nil)}
      {:error, _reason} -> {:noreply, assign(socket, history: nil, failed?: true)}
    end
  end

  def handle_async(:history, {:exit, _reason}, socket),
    do: {:noreply, assign(socket, loading?: false, history: nil, failed?: true)}

  @impl true
  def render(assigns) do
    ~H"""
    <section id={@id} class="flex min-h-full flex-col gap-4" aria-label="Metrics history" aria-busy={to_string(@loading?)}>
      <div id={"#{@id}-toolbar"} class="metric-toolbar">
        <div class="metric-toolbar-timeframes" role="group" aria-label="Timeframe">
          <button
            :for={timeframe <- @timeframes}
            id={"#{@id}-timeframe-#{timeframe.id}"}
            type="button"
            class="log-filter"
            aria-pressed={to_string(@timeframe == timeframe.id)}
            phx-click="select_timeframe"
            phx-value-timeframe={timeframe.id}
            phx-target={@myself}
          >
            {timeframe.label}
          </button>
        </div>
        <div class="ml-auto flex items-center gap-1.5" role="group" aria-label="Disk and network">
          <span class="text-xs text-low-visibility" aria-hidden="true">Disk and network</span>
          <button
            :for={{view, label} <- [rate: "Rate", total: "Total"]}
            id={"#{@id}-view-#{view}"}
            type="button"
            class="log-filter"
            aria-pressed={to_string(@view == view)}
            phx-click="select_view"
            phx-value-view={view}
            phx-target={@myself}
          >
            {label}
          </button>
        </div>
        <button id={"#{@id}-reload"} type="button" class="quiet-button" phx-click="reload_metrics" phx-target={@myself}>
          <.icon name="hero-arrow-path" class={["size-3.5", @loading? && "motion-safe:animate-spin"]} /> Reload
        </button>
      </div>

      <div
        :if={charts?(@history)}
        id={"#{@id}-charts"}
        class={["grid gap-3 transition-opacity md:grid-cols-2", @loading? && "opacity-50"]}
      >
        <MetricChart.render
          :for={field <- Metrics.fields()}
          id={"#{@id}-chart-#{field.name}"}
          field={field}
          series={@history.series[field.name]}
          total?={@view == :total and Metrics.summable?(field)}
          from={@history.from}
          to={@history.to}
        />
      </div>

      <div
        :if={not charts?(@history)}
        id={"#{@id}-empty"}
        class="modal-card grid flex-1 place-content-center justify-items-center gap-2 p-10 text-center"
      >
        <.icon name="hero-chart-bar" class="size-6 text-low-visibility" />
        <p class="text-sm font-medium text-mid-visibility">{message(assigns)}</p>
      </div>

      <p
        :if={@history}
        id={"#{@id}-database-time"}
        class="sticky bottom-0 mt-auto self-end rounded-md border border-secondary bg-primary px-2 py-1 font-mono text-xs tabular-nums text-low-visibility"
        title={"Up to #{@history.to |> Datetime.utc_to_timezone() |> Datetime.prettify()}"}
      >
        Database: {milliseconds(@history.database_us)}
      </p>
    </section>
    """
  end

  defp charts?(nil), do: false
  defp charts?(%{series: series}), do: series != %{}

  defp message(%{failed?: true}), do: "The metrics could not be read. The server log says why."
  defp message(%{collection: nil}), do: "Loading metrics…"

  defp message(%{collection: :off}),
    do: "Nothing is stored for this time. Turn on \"Metrics history\" in the settings to measure containers."

  defp message(%{collection: :unsupported}), do: "The agent of this host is too old to send metrics. Upgrade it to see them here."
  defp message(%{collection: :disconnected}), do: "Nothing is stored for this time, and this host is not connected."

  defp message(_assigns),
    do: "Nothing is stored for this time. Running containers are measured every #{Metrics.interval_seconds()} seconds."

  defp milliseconds(microseconds) when microseconds < 10_000, do: "#{Float.round(microseconds / 1_000, 1)} ms"
  defp milliseconds(microseconds), do: "#{round(microseconds / 1_000)} ms"
end
