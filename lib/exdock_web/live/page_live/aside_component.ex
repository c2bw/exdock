defmodule ExdockWeb.PageLive.AsideComponent do
  @moduledoc """
  Shared sidebar shell used by the main LiveView pages.

  Page-specific controls are passed through slots/components while this module
  owns the consistent node list, render-statistics display, and sidebar layout.
  """

  use ExdockWeb, :html

  attr :nodes_list, :list, required: true
  attr :current_node, :string, default: nil
  attr :current_page, :string, default: nil
  attr :log, :list, required: true
  attr :show_render_stats?, :boolean, required: true
  attr :client_latency, :any, required: true
  attr :js_render_time, :any, required: true
  attr :server_render_time, :any, required: true

  slot :inner_content

  def render(assigns) do
    ~H"""
    <aside
      id="left-sidebar"
      class="sidebar-shell flex w-64 shrink-0 flex-col justify-start overflow-x-hidden overflow-y-auto border-r border-primary px-3 pb-3 pt-5"
      aria-label="Cluster controls"
    >
      <nav class="mb-4 space-y-0.5 border-b border-primary pb-4 lg:hidden" aria-label="Mobile navigation">
        <.link
          :for={item <- ExdockWeb.Components.Sidebar.navigation()}
          navigate={item.path}
          class="nav-link nav-link--block"
          aria-current={item.page == @current_page && "page"}
        >
          <.icon name={item.icon} class="size-4" /> {item.text}
        </.link>
        <button type="button" class="nav-link nav-link--block" phx-click={show_lazy_modal("settings-page")}>
          <.icon name="hero-adjustments-horizontal" class="size-4" /> Settings
        </button>
      </nav>
      <%!-- Node info --%>
      <ExdockWeb.PageLive.AsideNodeInfo.render
        id="aside-node-info"
        nodes_list={@nodes_list}
        current_node={@current_node}
        nodes_count={@nodes_list |> length()}
      /> <%!-- Page-specific controls --%> {render_slot(@inner_content)}
      <%!-- Latest activity, filling the remaining height --%>
      <ExdockWeb.PageLive.Log.sidebar id="sidebar-activity" log={@log} />
      <%!-- Render statistics --%>
      <ExdockWeb.PageLive.RenderStatistics.render
        id="aside-render-statistics"
        show?={@show_render_stats?}
        client_latency={@client_latency}
        js_render_time={@js_render_time}
        server_render_time={@server_render_time}
      /> <%!-- Default footer --%> <ExdockWeb.PageLive.AsideFooter.render id="aside-footer" />
    </aside>
    """
  end
end
