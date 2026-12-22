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
      <p class="text-sm text-mid-visibility">
        <span class="font-semibold text-high-visibility">{@running}</span> of {@total} containers running
      </p>
      <div :if={@total > 0} class="mt-2 flex h-2 gap-px overflow-hidden rounded-full" aria-hidden="true">
        <span :for={segment <- @segments} class={segment.color} style={"flex: #{segment.count}"} />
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

  defp segments(status_items, stopped) do
    items =
      Enum.map(status_items, &%{label: segment_label(&1.label), count: &1.count, color: &1.bar_color}) ++
        [%{label: "stopped", count: stopped, color: "bg-[var(--line-strong)]"}]

    Enum.filter(items, &(&1.count > 0))
  end

  defp segment_label("Errored"), do: "failed check"
  defp segment_label("Unknown"), do: "not checked"
  defp segment_label("Outdated"), do: "to update"
  defp segment_label("Updated"), do: "up to date"
end
