defmodule ExdockWeb.HomepageLive.Overview do
  @moduledoc "Cluster totals and the prompt to check containers for updates."

  use ExdockWeb, :html

  attr :info, :map, required: true
  attr :nodes_count, :integer, required: true
  attr :problems, :integer, required: true

  def render(assigns) do
    running = assigns.info.containers.running

    assigns =
      assign(assigns,
        running: running,
        total: assigns.info.containers.combined,
        images: assigns.info.images,
        updates: running.counters.status.outdated.count,
        unchecked: running.counters.status.unknown.count
      )

    ~H"""
    <section id="cluster-overview" class="space-y-4" aria-label="Cluster overview">
      <dl class="grid grid-cols-2 gap-3 md:grid-cols-3 2xl:grid-cols-6">
        <.tile
          id="overview-problems"
          label="Needs attention"
          value={@problems}
          icon="hero-exclamation-triangle"
          tone={if(@problems > 0, do: "text-error", else: "text-success")}
        />
        <.tile
          id="overview-updates"
          label="Updates available"
          value={@updates}
          icon="hero-arrow-down-on-square"
          tone={if(@updates > 0, do: "text-warning", else: "text-success")}
        />
        <.tile
          id="overview-containers"
          label="Containers running"
          value={@running.containers_count}
          total={@total.containers_count}
          icon="hero-cube"
        />
        <.tile
          id="overview-stacks"
          label="Stacks running"
          value={@running.stacks_count}
          total={@total.stacks_count}
          icon="hero-square-3-stack-3d"
        />
        <.tile
          id="overview-images"
          label="Images in use"
          value={@images.in_use.images_count}
          total={@images.combined.images_count}
          icon="hero-square-2-stack"
        />
        <.tile id="overview-nodes" label="Nodes connected" value={@nodes_count} icon="hero-server-stack" />
      </dl>

      <div
        :if={@unchecked > 0}
        id="unchecked-notice"
        class="flex flex-wrap items-center justify-between gap-3 rounded-xl border border-secondary bg-primary-lighter px-4 py-3"
      >
        <p class="text-sm text-mid-visibility">
          {if(@unchecked == 1, do: "1 running container has", else: "#{@unchecked} running containers have")} not been checked for updates yet.
        </p>
        <button
          id="check-updates-button"
          type="button"
          phx-click="registry_fetch"
          class="btn-primary px-3 py-1.5 text-xs phx-click-loading:opacity-60"
        >
          Check for updates
        </button>
      </div>
    </section>
    """
  end

  attr :id, :string, required: true
  attr :label, :string, required: true
  attr :value, :integer, required: true
  attr :total, :integer, default: nil
  attr :icon, :string, required: true
  attr :tone, :string, default: "text-high-visibility"

  defp tile(assigns) do
    ~H"""
    <div id={@id} class="rounded-xl border border-secondary bg-primary-lighter px-4 py-3">
      <dt class="flex items-center gap-2 text-xs text-low-visibility">
        <.icon name={@icon} class="size-4 shrink-0" />
        <span class="truncate">{@label}</span>
      </dt>
      <dd class={["mt-1 text-2xl font-semibold tabular-nums", @tone]}>
        {@value}<span :if={@total} class="text-sm font-medium text-low-visibility"> of {@total}</span>
      </dd>
    </div>
    """
  end
end
