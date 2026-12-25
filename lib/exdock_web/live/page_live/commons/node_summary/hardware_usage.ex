defmodule ExdockWeb.Commons.NodeSummary.HardwareUsage do
  @moduledoc "Current aggregate container resource usage for a node."

  use ExdockWeb, :html

  attr :id, :string, required: true
  attr :platform, :string, default: nil
  attr :rows, :list, required: true
  attr :monitoring_enabled?, :boolean, default: true

  def render(assigns) do
    assigns = assign(assigns, :metrics, List.flatten(assigns.rows))
    assigns = assign(assigns, :measured?, Enum.any?(assigns.metrics, &(&1.value != "-")))

    ~H"""
    <section
      id={@id}
      class="overflow-hidden rounded-xl border border-secondary bg-primary-lighter shadow-sm"
      aria-labelledby={"#{@id}-title"}
    >
      <div class="flex items-center justify-between border-b border-secondary px-3 py-2">
        <div class="flex min-w-0 items-center gap-2.5">
          <div class="min-w-0">
            <h2 id={"#{@id}-title"} class="truncate text-xs font-semibold text-high-visibility">
              Hardware Usage
            </h2>
            <p class="truncate text-xs leading-4 text-low-visibility">
              Aggregate usage across this node's containers
            </p>
          </div>
        </div>

        <div class="ms-3 flex shrink-0 items-center gap-1.5">
          <span
            :if={@platform}
            id={"#{@id}-platform"}
            class="inline-flex items-center gap-1 rounded-full border border-secondary bg-secondary px-2 py-0.5 font-mono text-xs font-semibold text-mid-visibility"
          >
            <.icon name="hero-computer-desktop" class="h-3 w-3" />
            {@platform}
          </span>
        </div>
      </div>

      <div class="grid grid-cols-2 gap-px bg-[var(--line-subtle)] sm:grid-cols-4">
        <.metric :for={metric <- @metrics} metric={metric} />
      </div>
      <p
        :if={not @measured?}
        id={"#{@id}-notice"}
        class="border-t border-secondary px-3 py-2.5 text-xs text-low-visibility"
      >
        {if(@monitoring_enabled?,
          do: "Waiting for the first measurements from this node. An agent that is too old sends none.",
          else: "Metrics are off. Turn them on in the settings to see load."
        )}
      </p>
    </section>
    """
  end

  attr :metric, :map, required: true

  defp metric(assigns) do
    ~H"""
    <div class="flex items-center gap-3 bg-primary-lighter px-3 py-3">
      <span class="grid size-10 shrink-0 place-items-center rounded-lg bg-secondary text-eye">
        <.icon name={@metric.icon} class="size-6" />
      </span>
      <div class="min-w-0">
        <p class="text-xs font-semibold text-low-visibility">{@metric.label}</p>
        <p class="font-mono text-base font-semibold leading-5 tracking-tight text-high-visibility">
          {@metric.value}
        </p>
        <p class="truncate text-xs text-low-visibility">{@metric.detail}</p>
      </div>
    </div>
    """
  end
end
