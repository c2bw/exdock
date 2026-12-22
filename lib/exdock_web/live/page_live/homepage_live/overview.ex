defmodule ExdockWeb.HomepageLive.Overview do
  @moduledoc "Cluster totals and the list of containers that need a decision."

  use ExdockWeb, :html

  alias ExdockWeb.PageLive.Utils.{IdUtils, URLParam}

  @visible_attention_items 6

  attr :info, :map, required: true
  attr :nodes_count, :integer, required: true
  attr :attention, :list, required: true

  def render(assigns) do
    running = assigns.info.containers.running
    problems = Enum.count(assigns.attention, &(&1.kind != :outdated))

    assigns =
      assign(assigns,
        running: running,
        total: assigns.info.containers.combined,
        images: assigns.info.images,
        updates: running.counters.status.outdated.count,
        unchecked: running.counters.status.unknown.count,
        problems: problems,
        visible: Enum.take(assigns.attention, @visible_attention_items),
        hidden_count: max(length(assigns.attention) - @visible_attention_items, 0)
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

      <div :if={@attention != []} id="attention-list" class="overflow-hidden rounded-xl border border-secondary bg-primary-lighter">
        <h2 class="border-b border-secondary px-4 py-3 text-sm font-semibold text-high-visibility">Needs a decision</h2>
        <ul class="divide-y divide-primary">
          <li :for={item <- @visible} id={IdUtils.create_id("attention-#{item.node}-#{item.name}")}>
            <.link
              navigate={~p"/containers/#{URLParam.encode(item.node)}"}
              class="flex items-center gap-3 px-4 py-2.5 transition-colors bg-hover"
            >
              <.icon name={kind_icon(item.kind)} class={["size-4 shrink-0", kind_tone(item.kind)]} />
              <span class="min-w-0 flex-1 truncate font-mono text-sm font-semibold text-high-visibility">{item.name}</span>
              <span class="hidden font-mono text-xs text-low-visibility sm:inline">{item.node}</span>
              <span class={["shrink-0 text-xs font-semibold", kind_tone(item.kind)]}>{kind_label(item.kind)}</span>
            </.link>
          </li>
        </ul>
        <p :if={@hidden_count > 0} class="border-t border-secondary px-4 py-2.5 text-xs text-low-visibility">
          {@hidden_count} more, listed on their node pages
        </p>
      </div>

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

  defp kind_label(:errored), do: "Image check failed"
  defp kind_label(:restarting), do: "Restarting"
  defp kind_label(:outdated), do: "Update available"

  defp kind_icon(:errored), do: "hero-exclamation-triangle"
  defp kind_icon(:restarting), do: "hero-arrow-path"
  defp kind_icon(:outdated), do: "hero-arrow-down-on-square"

  defp kind_tone(:outdated), do: "text-warning"
  defp kind_tone(_kind), do: "text-error"
end
