defmodule ExdockWeb.HomepageLive.NodeCard do
  @moduledoc "Dashboard card summarizing one node's health, load, and actions."

  use ExdockWeb, :html

  alias Exdock.Datetime
  alias ExdockWeb.Commons.NodeSummary.{Actions, Health, ViewModel}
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

    assigns =
      assign(assigns,
        model: model,
        metrics: List.flatten(model.resource_rows),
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
          <div class="flex min-w-0 flex-wrap items-baseline gap-x-3">
            <.link navigate={@path} class="min-w-0">
              <p class="truncate font-mono text-base font-bold text-high-visibility">{@nodename}</p>
            </.link>
            <span
              :if={@model.staleness.icon}
              class={["shrink-0 text-xs", @model.staleness.color]}
              title="Time since this node was last refreshed"
            >
              Updated {@model.staleness.text}
            </span>
          </div>
          <span
            :if={@model.state_icons.restarting}
            class="inline-flex items-center gap-1 text-xs font-semibold text-eye-secondary"
          >
            <.icon name="hero-arrow-path" class="size-4" /> Restarting
          </span>
          <div class="ms-auto shrink-0">
            <Actions.render model={@model} modal_id={@modal_id} />
          </div>
        </header>

        <Health.render model={@model} containers={@node_info.containers} />

        <dl :if={@resources_enabled?} id={"#{@id}-resources"} class="grid grid-cols-2 gap-x-4 gap-y-2 sm:grid-cols-4">
          <div :for={metric <- @metrics} class="flex min-w-0 items-center gap-2" title={metric.detail}>
            <.icon name={metric.icon} class="size-5 shrink-0 text-eye" />
            <div class="min-w-0">
              <dt class="text-xs text-low-visibility">{metric.label}</dt>
              <dd class="truncate font-mono text-sm font-semibold tabular-nums text-high-visibility">
                {metric.value}
              </dd>
            </div>
          </div>
        </dl>
        <p :if={!@resources_enabled?} class="text-xs text-low-visibility">
          Resource monitoring is off. Turn on container resources in Settings to see load.
        </p>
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
end
