defmodule ExdockWeb.HomepageLive.NodeCard do
  @moduledoc "Dashboard card summarizing one node's health, load, and actions."

  use ExdockWeb, :html

  alias Exdock.Datetime
  alias ExdockWeb.Commons.NodeSummary.{Actions, ViewModel}
  alias ExdockWeb.PageLive.Utils.{IdUtils, URLParam}

  attr :id, :string, required: true
  attr :nodename, :string, required: true
  attr :node_settings, :any, required: true
  attr :node_last_fetch, :any, required: true
  attr :node_info, :map, required: true
  attr :resource_rows, :list, required: true
  attr :resources_enabled?, :boolean, required: true
  attr :clock_now, :any, required: true

  def render(assigns) do
    model =
      ViewModel.new(%{
        summary_type: :containers,
        nodename: assigns.nodename,
        node_info: assigns.node_info,
        node_settings: assigns.node_settings,
        resource_rows: assigns.resource_rows,
        clock_now: assigns.clock_now,
        fetch_staleness: Datetime.elapsed_to_staleness(assigns.node_last_fetch, assigns.clock_now),
        since_last_fetch: Datetime.elapsed_since(assigns.node_last_fetch, assigns.clock_now)
      })

    running = assigns.node_info.containers.running.containers_count
    total = assigns.node_info.containers.combined.containers_count

    assigns =
      assign(assigns,
        model: model,
        metrics: List.flatten(model.resource_rows),
        running: running,
        total: total,
        segments: segments(model.status.items, total - running),
        modal_id: IdUtils.create_id("node-settings" <> assigns.id),
        path: ~p"/containers/#{URLParam.encode(assigns.nodename)}",
        settings_form: to_form(%{"node" => assigns.nodename, "key" => "web_ui", "val" => ""})
      )

    ~H"""
    <li>
      <article
        id={"#{@id}-header"}
        class="flex h-full cursor-pointer flex-col gap-4 rounded-xl border border-secondary bg-primary-lighter p-4 transition-colors duration-150 hover:border-[var(--accent)]"
        phx-click={Phoenix.LiveView.JS.navigate(@path)}
      >
        <header class="flex items-center gap-3">
          <.icon name="hero-server-stack" class="size-5 shrink-0 text-eye" />
          <.link navigate={@path} class="min-w-0 flex-1">
            <p class="truncate font-mono text-base font-bold text-high-visibility">{@nodename}</p>
          </.link>
          <span
            :if={@model.state_icons.restarting}
            class="inline-flex items-center gap-1 text-xs font-semibold text-eye-secondary"
          >
            <.icon name="hero-arrow-path" class="size-4" /> Restarting
          </span>
          <span
            :if={@model.staleness.icon}
            class={["shrink-0 text-xs", @model.staleness.color]}
            title="Time since this node was last refreshed"
          >
            {@model.staleness.text}
          </span>
        </header>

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

        <dl :if={@resources_enabled?} class="grid grid-cols-2 gap-x-4 gap-y-2 sm:grid-cols-4">
          <div :for={metric <- @metrics} title={metric.detail}>
            <dt class="text-xs text-low-visibility">{metric.label}</dt>
            <dd class="font-mono text-sm font-semibold tabular-nums text-high-visibility">{metric.value}</dd>
          </div>
        </dl>
        <p :if={!@resources_enabled?} class="text-xs text-low-visibility">
          Resource monitoring is off. Turn on container resources in Settings to see load.
        </p>

        <footer class="mt-auto border-t border-secondary pt-3">
          <Actions.render model={@model} modal_id={@modal_id} labels?={true} />
        </footer>
      </article>

      <.modal id={@modal_id}>
        <ExdockWeb.PageLive.NodeSettingsModal.render
          id={IdUtils.create_id("node-settings-component" <> @id)}
          form={@settings_form}
          settings={@node_settings}
          node={@nodename}
        />
      </.modal>
    </li>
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
