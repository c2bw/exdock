defmodule ExdockWeb.Commons.NodeSummary.Health do
  @moduledoc "Running count and update-state breakdown shared by node cards and headers."

  use ExdockWeb, :html

  alias ExdockWeb.Commons.ContainerCells

  attr :model, :map, required: true
  attr :containers, :map, required: true
  attr :cells, :list, required: true

  def render(assigns) do
    running = assigns.containers.running.containers_count
    total = assigns.containers.combined.containers_count

    assigns =
      assign(assigns,
        running: running,
        total: total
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
      <div :if={@cells != []} class="mt-3 space-y-2">
        <ContainerCells.cells cells={@cells} size={ContainerCells.size(length(@cells))} />
        <ContainerCells.legend cells={@cells} />
      </div>
    </div>
    """
  end
end
