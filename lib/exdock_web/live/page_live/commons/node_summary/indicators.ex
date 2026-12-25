defmodule ExdockWeb.Commons.NodeSummary.Indicators do
  @moduledoc "Last-update clock and container lifecycle icons shown next to a node name."

  use ExdockWeb, :html

  @restarting "A container is restarting"
  @just_started "A container just started"

  attr :model, :map, required: true
  attr :compact?, :boolean, default: false, doc: "shows the clock without its text, which stays in the tooltip"

  def render(assigns) do
    assigns = assign(assigns, :live, Map.get(assigns.model, :live))

    ~H"""
    <span
      :if={@live}
      data-live-updates={@live.status}
      class={["inline-flex shrink-0 items-center gap-1 text-xs", @live.color]}
      title={@live.title}
    >
      <.icon name={@live.icon} class="size-4" /><span class={@compact? && "sr-only"}>{@live.label}</span>
    </span>
    <span
      :if={@model.staleness.icon && !live?(@live)}
      class={["inline-flex shrink-0 items-center gap-1 text-xs", @model.staleness.color]}
      title={"Updated #{@model.staleness.text}"}
    >
      <.icon name={@model.staleness.icon} class="size-4" /><span :if={!@compact?}>Updated {@model.staleness.text}</span>
    </span>
    <.lifecycle icon={@model.state_icons.restarting} state="restarting" label={restarting()} compact?={@compact?} />
    <.lifecycle
      icon={@model.state_icons.recently_started}
      state="just-started"
      label={just_started()}
      compact?={@compact?}
    />
    """
  end

  @doc "Describes the visible icons in words, for a parent that replaces its accessible name."
  @spec describe(map()) :: [String.t()]
  def describe(%{state_icons: icons, staleness: staleness} = model) do
    live = Map.get(model, :live)

    [
      live && String.downcase(live.label),
      staleness.icon && !live?(live) && "updated #{staleness.text}",
      icons.restarting && String.downcase(@restarting),
      icons.recently_started && String.downcase(@just_started)
    ]
    |> Enum.filter(& &1)
  end

  # The time of the last update means nothing while changes arrive as they happen.
  defp live?(live), do: match?(%{status: :live}, live)

  defp restarting, do: @restarting
  defp just_started, do: @just_started

  attr :icon, :map, required: true
  attr :state, :string, required: true
  attr :label, :string, required: true
  attr :compact?, :boolean, required: true

  defp lifecycle(assigns) do
    ~H"""
    <span :if={@icon} class="inline-flex shrink-0" data-lifecycle={@state} title={@label}>
      <.icon name={@icon.icon} class={[if(@compact?, do: "size-4", else: "size-5"), @icon.color]} />
      <span class="sr-only">{@label}</span>
    </span>
    """
  end
end
