defmodule ExdockWeb.Commons.NodeSummary.Indicators do
  @moduledoc "Last-update clock and container lifecycle icons shown next to a node name."

  use ExdockWeb, :html

  attr :model, :map, required: true

  def render(assigns) do
    ~H"""
    <span
      :if={@model.staleness.icon}
      class={["inline-flex shrink-0 items-center gap-1 text-xs", @model.staleness.color]}
      title="Time since this node was last refreshed"
    >
      <.icon name={@model.staleness.icon} class="size-4" /> Updated {@model.staleness.text}
    </span>
    <.lifecycle icon={@model.state_icons.restarting} state="restarting" label="A container is restarting" />
    <.lifecycle icon={@model.state_icons.recently_started} state="just-started" label="A container just started" />
    """
  end

  attr :icon, :map, required: true
  attr :state, :string, required: true
  attr :label, :string, required: true

  defp lifecycle(assigns) do
    ~H"""
    <span :if={@icon} class="inline-flex shrink-0" data-lifecycle={@state} title={@label}>
      <.icon name={@icon.icon} class={["size-5", @icon.color]} />
      <span class="sr-only">{@label}</span>
    </span>
    """
  end
end
