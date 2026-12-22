defmodule ExdockWeb.ImagesLive.Registries do
  @moduledoc "Sidebar card listing the registries the cluster's images come from."

  use ExdockWeb, :html

  attr :id, :string, required: true
  attr :registries, :list, required: true

  def render(assigns) do
    ~H"""
    <section :if={@registries != []} id={@id} class="sidebar-card mt-4 p-2" aria-labelledby={"#{@id}-title"}>
      <div class="flex items-center justify-between px-1.5 pb-2 pt-1">
        <div class="flex min-w-0 items-center gap-2.5">
          <span class="control-icon-tile sidebar-icon-tile size-8">
            <.icon name="hero-cloud" class="size-4" />
          </span>
          <div class="min-w-0">
            <p id={"#{@id}-title"} class="font-mono text-xs font-bold tracking-tight text-high-visibility">Registries</p>
            <p class="font-mono text-xs text-low-visibility">Images per source</p>
          </div>
        </div>
        <span class="sidebar-count" aria-label={"#{length(@registries)} registries"}>{length(@registries)}</span>
      </div>

      <ul class="max-h-60 overflow-y-auto">
        <li
          :for={{provider, count} <- @registries}
          class="flex items-center justify-between gap-3 rounded-md px-2 py-1.5 text-xs transition-colors hover:bg-[var(--surface-hover)]"
        >
          <span class="min-w-0 truncate font-semibold text-high-visibility" title={provider}>{provider}</span>
          <span class="font-mono font-bold tabular-nums text-mid-visibility">{count}</span>
        </li>
      </ul>
    </section>
    """
  end
end
