defmodule ExdockWeb.ContainersLive.ContainerListRow.BuildCell do
  @moduledoc false

  use ExdockWeb, :html

  attr :build, :map, required: true

  def render(assigns) do
    ~H"""
    <%= case @build.mode do %>
      <% :comparison -> %>
        <p class="container-build-comparison">
          <span class="text-xs tracking-tighter">local</span><span class="text-xs font-semibold tracking-tighter text-mid-visibility">[{@build.local}]</span>
          <%= if @build.remote do %>
            <span class="text-xs tracking-tighter">remote</span><span class="text-xs font-semibold tracking-tighter text-mid-visibility">[{@build.remote}]</span>
            → <span class="font-semibold tracking-tighter text-high-visibility">{@build.age_days}</span>
            <span class="text-xs tracking-tighter">days</span>
          <% end %>
        </p>
      <% :unknown -> %>
        <p class="container-build-date" title="Docker no longer lists the image of this container">unknown</p>
      <% :current -> %>
        <p class="container-build-date">
          <time datetime={@build.local} title={@build.local}>{@build.relative}</time>
        </p>
    <% end %>
    """
  end
end
