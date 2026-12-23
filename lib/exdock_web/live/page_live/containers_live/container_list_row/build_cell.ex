defmodule ExdockWeb.ContainersLive.ContainerListRow.BuildCell do
  @moduledoc false

  use ExdockWeb, :html

  attr :build, :map, required: true

  def render(assigns) do
    ~H"""
    <%= case @build.mode do %>
      <% :comparison -> %>
        <p class="container-build-comparison">
          <span class="container-build-side">
            <span>local</span>
            <span class="font-semibold text-mid-visibility">[{@build.local}]</span>
          </span>
          <span :if={@build.remote} class="container-build-side">
            <span>remote</span>
            <span class="font-semibold text-mid-visibility">[{@build.remote}]</span>
            <span aria-hidden="true">→</span>
            <span class="font-semibold text-high-visibility">{@build.age_days}</span>
            <span>days</span>
          </span>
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
