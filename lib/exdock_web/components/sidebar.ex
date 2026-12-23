defmodule ExdockWeb.Components.Sidebar do
  @moduledoc """
  Shared controls for page sidebars.

  Keeps primary data actions and secondary modal actions visually and
  behaviorally consistent across all LiveView pages.
  """

  use ExdockWeb, :html

  alias Phoenix.LiveView.JS

  @doc "Primary destinations shared by the navbar and the small-screen drawer."
  def navigation do
    [
      %{page: "homepage-index", text: "Dashboard", icon: "hero-home", path: ~p"/"},
      %{page: "stacks-index", text: "Stacks", icon: "hero-rectangle-stack", path: ~p"/stacks"},
      %{page: "automation-index", text: "Automation", icon: "hero-calendar", path: ~p"/automation"},
      %{page: "images-index", text: "Images", icon: "hero-square-2-stack", path: ~p"/images"},
      %{page: "releases-index", text: "Releases", icon: "hero-rocket-launch", path: ~p"/releases"}
    ]
  end

  @doc "Opens or closes the sidebar where it is presented as a drawer."
  def toggle_drawer do
    %JS{}
    |> JS.toggle_attribute({"data-open", "true"}, to: "#left-sidebar")
    |> JS.toggle_attribute({"data-open", "true"}, to: "#sidebar-backdrop")
    |> JS.toggle_attribute({"aria-expanded", "true", "false"}, to: "#sidebar-toggle")
  end

  def close_drawer do
    %JS{}
    |> JS.remove_attribute("data-open", to: "#left-sidebar")
    |> JS.remove_attribute("data-open", to: "#sidebar-backdrop")
    |> JS.set_attribute({"aria-expanded", "false"}, to: "#sidebar-toggle")
  end

  def toggle_activity do
    JS.toggle(
      to: "#activity-panel",
      display: "flex",
      time: 160,
      in: {"transition ease-out duration-150", "opacity-0 translate-x-4", "opacity-100 translate-x-0"},
      out: {"transition ease-in duration-150", "opacity-100 translate-x-0", "opacity-0 translate-x-4"}
    )
  end

  def close_activity do
    JS.hide(
      to: "#activity-panel",
      time: 160,
      transition: {"transition ease-in duration-150", "opacity-100 translate-x-0", "opacity-0 translate-x-4"}
    )
  end

  attr :id, :string, required: true
  attr :click, :any, required: true
  attr :text, :string, required: true
  attr :hint, :string, required: true
  attr :icon, :string, required: true

  def action(assigns) do
    ~H"""
    <button
      id={@id}
      type="button"
      phx-click={@click}
      class="control-lift-action sidebar-primary-action group phx-click-loading:opacity-60"
    >
      <span class="control-icon-tile sidebar-action-icon">
        <.icon name={@icon} class="h-4 w-4 transition-transform group-hover:scale-110" />
      </span>

      <span class="min-w-0 flex-1 text-left">
        <span class="block truncate font-mono text-xs font-bold tracking-tight text-high-visibility">{@text}</span>
        <span class="mt-0.5 block truncate font-mono text-xs text-low-visibility">{@hint}</span>
      </span>

      <span class="sidebar-action-affordance">
        <.icon name="hero-chevron-right" class="h-3.5 w-3.5 transition-transform group-hover:translate-x-0.5" />
      </span>
    </button>
    """
  end

  attr :id, :string, required: true
  attr :click, :any, required: true
  attr :text, :string, required: true
  attr :icon, :string, default: "hero-ellipsis-horizontal"

  def secondary_action(assigns) do
    ~H"""
    <button id={@id} type="button" class="sidebar-secondary-action group" phx-click={@click}>
      <span>{@text}</span> <.icon name={@icon} class="h-3.5 w-3.5 transition-transform group-hover:translate-x-0.5" />
    </button>
    """
  end
end
