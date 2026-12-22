defmodule ExdockWeb.ImagesLive.AsideUserInput do
  use ExdockWeb, :html

  attr :id, :string, required: true

  def render(assigns) do
    ~H"""
    <div class="mt-4 flex flex-col space-y-4">
      <div class="w-full place-self-center space-y-2">
        <ExdockWeb.Components.Sidebar.action
          id="images-node-refresh-button"
          click="node_refresh_cluster"
          text="refresh nodes"
          hint="Reload node state"
          icon="hero-arrow-path"
        />
      </div>
    </div>
    """
  end
end
