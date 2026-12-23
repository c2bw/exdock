defmodule ExdockWeb.PageLive.LogModal.Entry do
  @moduledoc "One item of the detailed activity timeline."

  use ExdockWeb, :html

  alias Exdock.Datetime
  alias ExdockWeb.PageLive.Log
  alias ExdockWeb.PageLive.Log.{EntryComponents, EntryViewModel}
  alias ExdockWeb.PageLive.LogModal.Timeline

  attr :id, :string, required: true
  attr :item, :map, required: true, doc: "a `Timeline` item"

  def render(assigns) do
    [%{log: log, view: view} = entry | _rest] = assigns.item.entries

    assigns =
      assign(assigns,
        log: log,
        view: view,
        problem?: Enum.any?(assigns.item.entries, &Timeline.problem?/1),
        icon: entry_icon(entry)
      )

    ~H"""
    <li id={@id} class="log-timeline-item" data-kind={@item.kind} data-problem={@problem?}>
      <span class={["log-timeline-icon", if(@problem?, do: "text-error", else: @icon.text_color)]} aria-hidden="true">
        <.icon name={@icon.icon} class="size-4" />
      </span>

      <div class="min-w-0 flex-1 pt-0.5">
        <div class="flex flex-wrap items-baseline justify-between gap-x-4">
          <div class="min-w-0 break-words text-sm font-medium text-high-visibility">
            <%= if @item.kind == :changes do %>
              {length(@item.entries)} container status changes
            <% else %>
              <.headline view={@view} />
            <% end %>
          </div>
          <p class="flex shrink-0 items-center gap-2 text-xs tabular-nums text-low-visibility">
            <span :if={@log.is_automated} class="inline-flex items-center gap-1">
              <.icon name="hero-calendar" class="size-3.5" /> Automated
            </span>
            <span :if={@log.end_time}>{DateTime.diff(@log.end_time, @log.start_time, :millisecond) / 1000}s</span>
            <time datetime={DateTime.to_iso8601(@log.start_time)}>
              {@log.start_time |> Datetime.utc_to_timezone() |> Datetime.prettify()}
            </time>
          </p>
        </div>

        <ul :if={@item.kind == :changes} class="mt-1.5 space-y-1">
          <li :for={change <- @item.entries}><.container_status view={change.view} /></li>
        </ul>
        <.details :if={@item.kind == :entry} id={"#{@id}-details"} view={@view} />
      </div>
    </li>
    """
  end

  defp entry_icon(%{log: %{entry_data: %{status: _status} = data}}), do: EntryViewModel.status(data)
  defp entry_icon(%{view: %{kind: :node_state, text_color: color}}), do: %{icon: "hero-server-stack", text_color: color}
  defp entry_icon(%{view: %{kind: :container_status}}), do: %{icon: "hero-cube", text_color: "text-eye"}
  defp entry_icon(_entry), do: %{icon: "hero-information-circle", text_color: "text-low-visibility"}

  attr :view, :map, required: true

  defp headline(assigns) do
    ~H"""
    <%= case @view.kind do %>
      <% :container_status -> %>
        <.container_status view={@view} />
      <% :releases_fetch -> %>
        {@view.text} <EntryComponents.release_count count={@view.new_releases_count} />
      <% :node_refresh -> %>
        {@view.text} <EntryComponents.refresh_counts counts={@view.counts} />
      <% :node_state -> %>
        <span class={@view.text_color}>{@view.text}</span> {@view.node}
      <% :unknown -> %>
        {@view.message_id |> to_string() |> String.replace("_", " ")}
      <% :limited_entries -> %>
      <% _text -> %>
        {Map.get(@view, :detailed_text, @view.text)}
    <% end %>
    """
  end

  attr :view, :map, required: true

  defp container_status(assigns) do
    ~H"""
    <p class="flex flex-wrap items-center gap-x-2 text-xs">
      <span class={["break-all font-mono font-semibold", Log.container_status_to_text_color(@view.new_status)]}>
        {@view.name}
      </span>
      <EntryComponents.container_transition old_status={@view.old_status} new_status={@view.new_status} />
      <span class="text-mid-visibility">{status_label(@view.new_status)}</span>
      <span class="text-low-visibility">on {@view.node}</span>
    </p>
    """
  end

  attr :id, :string, required: true
  attr :view, :map, required: true

  defp details(%{view: %{kind: :node_refresh}} = assigns) do
    ~H"""
    <p class="mt-0.5 break-words text-xs text-low-visibility">{Enum.join(@view.nodes, ", ")}</p>
    <details :if={@view.detailed?} id={@id} class="mt-1 text-xs" phx-hook="CollapsibleState">
      <summary class="w-fit cursor-pointer text-low-visibility transition-colors hover:text-[var(--accent)]">
        Show {length(@view.changes)} {if(length(@view.changes) == 1, do: "change", else: "changes")}
      </summary>
      <ul class="mt-1.5 space-y-1">
        <.change
          :for={{node, container, status} <- @view.changes}
          node={node}
          container={container}
          presentation={change_presentation(status)}
        />
      </ul>
    </details>
    """
  end

  defp details(%{view: %{kind: :list}} = assigns) do
    ~H"""
    <p class="mt-0.5 break-words font-mono text-xs text-low-visibility">{Enum.map_join(@view.list, ", ", &list_item/1)}</p>
    """
  end

  defp details(%{view: %{kind: :stack_action}} = assigns) do
    ~H"""
    <ul :if={@view.image_changes != []} id={@id} class="mt-1 space-y-0.5 text-xs text-low-visibility">
      <li :for={change <- @view.image_changes} data-role="image-change" class="flex flex-wrap items-baseline gap-x-2">
        <span class="text-mid-visibility">{change.service}</span>
        <span class="break-all">{change.image}</span>
        <span class="font-mono">{change.from} → {change.to}</span>
      </li>
    </ul>
    """
  end

  defp details(assigns), do: ~H""

  attr :node, :any, required: true
  attr :container, :any, required: true
  attr :presentation, :map, required: true

  defp change(assigns) do
    ~H"""
    <li class="flex flex-wrap items-center gap-x-2">
      <.icon name={@presentation.icon} class={["size-3.5", @presentation.color]} />
      <span class="break-all font-mono font-semibold text-mid-visibility">{@container}</span>
      <span class={@presentation.color}>{@presentation.label}</span>
      <span class="text-low-visibility">on {@node}</span>
    </li>
    """
  end

  defp change_presentation({:new, _state}), do: %{icon: "hero-plus", color: "text-green-800", label: "added"}
  defp change_presentation({:ok, :vanished}), do: %{icon: "hero-minus", color: "text-yellow-800", label: "removed"}
  defp change_presentation({:ok, true}), do: %{icon: "hero-arrow-long-up", color: "text-lime-700", label: "started"}
  defp change_presentation({:ok, false}), do: %{icon: "hero-arrow-long-down", color: "text-amber-700", label: "stopped"}
  defp change_presentation({:error, _error}), do: %{icon: "hero-exclamation-triangle", color: "text-error", label: "failed"}

  defp status_label(:updated), do: "up to date"
  defp status_label(:outdated), do: "outdated"
  defp status_label(:unknown), do: "not checked"
  defp status_label(:new_container), do: "new"
  defp status_label(_error), do: "check failed"

  defp list_item(item) when is_binary(item), do: item
  defp list_item(item), do: inspect(item)
end
