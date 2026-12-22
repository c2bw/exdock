defmodule ExdockWeb.Commons.NodeSummary.Health do
  @moduledoc "Running count and update-state breakdown shared by node cards and headers."

  use ExdockWeb, :html

  attr :model, :map, required: true
  attr :containers, :map, required: true

  def render(assigns) do
    running = assigns.containers.running.containers_count
    total = assigns.containers.combined.containers_count

    assigns =
      assign(assigns,
        running: running,
        total: total,
        segments: segments(assigns.model.status.items, total - running)
      )

    ~H"""
    <div>
      <div class="flex flex-wrap items-center gap-x-4 gap-y-1 text-sm text-mid-visibility">
        <p class="inline-flex items-center gap-1.5">
          <.icon name="hero-cube" class="size-4 text-low-visibility" />
          <span><span class="font-semibold text-high-visibility">{@running}</span> of {@total} containers running</span>
        </p>
        <p
          :for={metric <- @model.metrics}
          :if={metric.label != "Containers"}
          class="inline-flex items-center gap-1.5"
        >
          <.icon name={metric.icon} class="size-4 text-low-visibility" />
          <span><span class="font-semibold text-high-visibility">{metric.value}</span> {String.downcase(metric.label)}</span>
        </p>
      </div>
      <div :if={@total > 0} class="mt-3 flex flex-wrap gap-[3px]" data-role="container-bars" aria-hidden="true">
        <%= for segment <- @segments, _container <- 1..segment.count do %>
          <span class={["h-6 w-1.5 rounded-sm", segment.color]} title={segment.label} />
        <% end %>
      </div>
      <ul class="mt-2 flex flex-wrap gap-x-4 gap-y-1 text-xs text-low-visibility">
        <li :for={segment <- @segments} class="inline-flex items-center gap-1.5">
          <span class={["size-2 rounded-full", segment.color]} aria-hidden="true" />
          {segment.count} {segment.label}
        </li>
      </ul>
    </div>
    """
  end

  # Colors match the container states on the dashboard map.
  defp segments(status_items, stopped) do
    items =
      Enum.map(status_items, &Map.put(segment(&1.label), :count, &1.count)) ++
        [%{label: "stopped", count: stopped, color: "bg-[var(--line-strong)]"}]

    Enum.filter(items, &(&1.count > 0))
  end

  defp segment("Errored"), do: %{label: "failed check", color: "bg-[var(--status-danger)]"}
  defp segment("Unknown"), do: %{label: "not checked", color: "bg-[var(--status-unknown)]"}
  defp segment("Outdated"), do: %{label: "to update", color: "bg-[var(--status-warning-bright)]"}
  defp segment("Updated"), do: %{label: "up to date", color: "bg-[var(--status-success-bright)]"}
end
