defmodule ExdockWeb.Components.Navbar do
  @moduledoc """
  Top navigation shared by authenticated LiveView pages.

  The navbar is intentionally small and stateless: page-level LiveViews own the
  modals and navigation state, while this component only emits navigation links,
  lazy-modal events, job status, the theme toggle, and session actions.
  """

  use ExdockWeb, :html

  alias ExdockWeb.Components.Sidebar

  attr :current_user, :any, default: nil
  attr :current_page, :string, default: nil
  attr :status, :any, default: nil

  @doc """
  Render the fixed application navigation bar.

  Operational pages pass `status`, which adds the sidebar, job status, and
  activity controls that only make sense next to a loaded page.
  """
  def render(assigns) do
    ~H"""
    <header
      id="app-navbar"
      class="fixed inset-x-0 top-0 z-40 h-12 border-b border-primary bg-tertiary shadow-[0_1px_0_rgb(255_255_255/0.04)] backdrop-blur-xl"
    >
      <div class="flex h-full items-center gap-2 px-3 sm:gap-3 sm:px-4">
        <button
          :if={@status}
          id="sidebar-toggle"
          type="button"
          class="grid size-9 shrink-0 place-items-center rounded-lg text-mid-visibility transition-colors bg-hover text-hover-high-visibility lg:hidden"
          phx-click={Sidebar.toggle_drawer()}
          aria-controls="left-sidebar"
          aria-expanded="false"
          aria-label="Toggle navigation"
        >
          <.icon name="hero-bars-3" class="size-5" />
        </button>

        <.link
          navigate={~p"/"}
          class="group flex shrink-0 items-center gap-2 rounded-lg px-1.5 py-1 transition-colors bg-hover"
          aria-label="Exdock home"
        >
          <img src={~p"/images/exdock.svg"} width="30" height="30" alt="" />
          <span class="hidden font-mono text-sm font-bold tracking-tight text-high-visibility sm:inline">Exdock</span>
        </.link>

        <nav :if={@current_user} class="ms-2 hidden items-center gap-1 lg:flex" aria-label="Primary navigation">
          <.nav_link
            :for={item <- Sidebar.navigation()}
            item={item}
            current?={item.page == @current_page}
          />
          <button
            type="button"
            class="nav-link"
            phx-click={show_lazy_modal("settings-page")}
            aria-label="Settings"
          >
            <.icon name="hero-adjustments-horizontal" class="size-4" /> Settings
          </button>
        </nav>

        <div class="ms-auto flex min-w-0 items-center gap-2 sm:gap-3">
          <ExdockWeb.PageLive.Status.render :if={@status} id="status-component" status={@status} />

          <button
            :if={@status}
            id="activity-toggle"
            type="button"
            class="nav-link shrink-0"
            phx-click={Sidebar.toggle_activity()}
            aria-controls="activity-panel"
            title="Activity log"
          >
            <.icon name="hero-clipboard-document-list" class="size-4" />
            <span class="sr-only xl:not-sr-only">Activity</span>
          </button>

          <ExdockWeb.Components.ToggleTheme.render />

          <%= if @current_user do %>
            <p class="hidden max-w-40 truncate font-mono text-xs text-low-visibility 2xl:block">{@current_user.email}</p>

            <.link href={~p"/users/log_out"} method="delete" class="nav-link shrink-0" title="Log out">
              <.icon name="hero-arrow-left-start-on-rectangle" class="size-4" />
              <span class="sr-only 2xl:not-sr-only">Log out</span>
            </.link>
          <% end %>
        </div>
      </div>
    </header>
    """
  end

  attr :item, :map, required: true
  attr :current?, :boolean, required: true

  # Navigation entries use LiveView navigation so page transitions do not force a
  # full browser reload.
  defp nav_link(assigns) do
    ~H"""
    <.link
      id={"nav-#{@item.page}"}
      navigate={@item.path}
      class="nav-link"
      aria-current={@current? && "page"}
    >
      <.icon name={@item.icon} class="size-4" /> {@item.text}
    </.link>
    """
  end
end
