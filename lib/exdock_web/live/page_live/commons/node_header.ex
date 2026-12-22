defmodule ExdockWeb.Commons.NodeHeader do
  @moduledoc "Node page header: identity, freshness, container health, and actions."

  use ExdockWeb, :html

  alias Exdock.Datetime
  alias ExdockWeb.Commons.NodeSummary.{Actions, HardwareUsage, Health, ViewModel}
  alias ExdockWeb.PageLive.Utils.IdUtils

  attr :id, :string, required: true
  attr :nodename, :string, required: true
  attr :node_settings, :any, required: true
  attr :node_metadata, :map, required: true
  attr :node_last_fetch, :any, required: true
  attr :node_info, :map, required: true
  attr :containers_extended, :map, required: true
  attr :monitoring_enabled?, :boolean, required: true
  attr :clock_now, :any, required: true

  def render(assigns) do
    assigns =
      assign(assigns,
        model:
          ViewModel.new(%{
            summary_type: :containers,
            nodename: assigns.nodename,
            node_info: assigns.node_info,
            node_metadata: assigns.node_metadata,
            node_settings: assigns.node_settings,
            containers_extended: assigns.containers_extended,
            clock_now: assigns.clock_now,
            fetch_staleness: Datetime.elapsed_to_staleness(assigns.node_last_fetch, assigns.clock_now),
            since_last_fetch: Datetime.elapsed_since(assigns.node_last_fetch, assigns.clock_now)
          }),
        modal_id: IdUtils.create_id("node-settings" <> assigns.id),
        settings_form: to_form(%{"node" => assigns.nodename, "key" => "web_ui", "val" => ""})
      )

    ~H"""
    <div class="space-y-3">
      <header
        id={"#{@id}-header"}
        class={[
          "group relative space-y-4 rounded-xl border border-secondary bg-primary-lighter p-4 transition-colors duration-200",
          "hover:border-[var(--accent)] hover:bg-secondary focus-within:border-[var(--accent)]"
        ]}
      >
        <%!-- Covers the card, so clicking anywhere but the actions returns to the node list. --%>
        <.link
          id={"#{@id}-back"}
          navigate={~p"/"}
          class="absolute inset-0 rounded-xl"
          title="Back to all nodes"
        >
          <span class="sr-only">Back to all nodes</span>
        </.link>

        <div class="flex flex-wrap items-center gap-x-3 gap-y-3">
          <.icon
            name="hero-chevron-left"
            class="size-5 shrink-0 text-low-visibility transition-transform duration-200 group-hover:-translate-x-0.5 group-hover:text-eye"
          />
          <.icon name="hero-server-stack" class="size-6 shrink-0 text-eye" />
          <h1 class="min-w-0 truncate font-mono text-xl font-bold text-high-visibility">{@nodename}</h1>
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
            Updated {@model.staleness.text}
          </span>
          <div class="relative z-10 ms-auto">
            <Actions.render model={@model} modal_id={@modal_id} labels?={true} />
          </div>
        </div>

        <Health.render model={@model} containers={@node_info.containers} />
      </header>

      <HardwareUsage.render
        id={"#{@id}-hardware-usage"}
        platform={@model.platform}
        rows={@model.resource_rows}
        monitoring_enabled?={@monitoring_enabled?}
      />

      <.modal id={@modal_id}>
        <ExdockWeb.PageLive.NodeSettingsModal.render
          id={IdUtils.create_id("node-settings-component" <> @id)}
          form={@settings_form}
          settings={@node_settings}
          node={@nodename}
        />
      </.modal>
    </div>
    """
  end
end
