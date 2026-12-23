defmodule ExdockWeb.PageLive.Log do
  @moduledoc """
  Renders server log lines in the left sidebar, the activity panel, and the
  detailed log modal.

  It receives already-collected log data from the parent LiveView and stays
  presentation-only.
  """

  use ExdockWeb, :html
  alias ExdockWeb.PageLive.Utils.IdUtils
  alias ExdockWeb.PageLive.Utils.ModalState

  @max_entries 50

  attr :id, :string, required: true
  attr :log, :list, required: true

  @doc "Renders the activity list inside the right-hand activity panel."
  def render(assigns) do
    ~H"""
    <div id={@id} class="flex min-h-0 flex-1 flex-col">
      <div class="log-scroll min-h-0 flex-1 overflow-y-auto overflow-x-hidden px-3 py-2">
        <.entries log={@log} />
      </div>

      <div class="border-t border-secondary p-3">
        <button
          id={"#{@id}-open-detail"}
          type="button"
          class="btn-secondary w-full px-3 py-2 text-xs"
          phx-click={show_lazy_modal("log-component-modal")}
        >
          Open detailed log
        </button>
      </div>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :log, :list, required: true

  @doc """
  Renders the at-a-glance activity list in the left sidebar.

  It takes the height left over by the other sidebar sections and scrolls inside it.
  """
  def sidebar(assigns) do
    ~H"""
    <section id={@id} class="mt-4 flex min-h-56 flex-1 basis-0 flex-col gap-2" aria-labelledby={"#{@id}-title"}>
      <div class="flex shrink-0 items-center justify-between px-0.5">
        <div class="flex min-w-0 items-center gap-2">
          <span class="control-icon-tile sidebar-icon-tile sidebar-icon-tile--compact">
            <.icon name="hero-clipboard-document-list" class="size-3.5" />
          </span>
          <p id={"#{@id}-title"} class="font-mono text-xs font-bold tracking-tight text-high-visibility">Activity</p>
        </div>
        <button
          id={"#{@id}-open-detail"}
          type="button"
          class="grid size-7 place-items-center rounded-lg text-low-visibility transition-colors bg-hover text-hover-high-visibility"
          phx-click={show_lazy_modal("log-component-modal")}
          aria-label="Open detailed log"
          title="Open detailed log"
        >
          <.icon name="hero-arrows-pointing-out" class="size-3.5" />
        </button>
      </div>

      <div class="sidebar-card log-scroll min-h-0 overflow-y-auto overflow-x-hidden px-1 py-1">
        <.entries log={@log} />
      </div>
    </section>
    """
  end

  attr :modals_to_render, :map, required: true
  attr :log, :list, required: true

  @doc "Renders the detailed log modal shared by the sidebar and the activity panel."
  def detail_modal(assigns) do
    ~H"""
    <.modal
      id="log-component-modal"
      title="Activity log"
      subtitle="The latest jobs and changes across your nodes, newest first."
      icon="hero-queue-list"
      max_width="max-w-3xl"
    >
      <.live_component
        module={ExdockWeb.PageLive.LogModal}
        id="log-component-modal-lc"
        render?={ModalState.render?(@modals_to_render, "log-component-modal")}
        log={@log}
      />
    </.modal>
    """
  end

  attr :log, :list, required: true

  defp entries(assigns) do
    ~H"""
    <table class="w-full table-fixed font-mono text-xs font-semibold text-low-visibility">
      <tbody class="log-entry-dividers whitespace-nowrap text-left">
        <%= for logline <- if(@log == [], do: [placeholder(:no_log)], else: filter_entries(@log)) do %>
          <%= if not logline.hidden do %>
            <ExdockWeb.PageLive.Log.Entry.render
              id={"logentry#{logline.id}" |> IdUtils.create_id()}
              entry_data={logline.entry_data}
              message_id={logline.message_id}
              message_data={logline.message_data}
            />
          <% end %>
        <% end %>
      </tbody>
    </table>
    """
  end

  def container_status_to_text_color(status) do
    cond do
      status == :new_container -> "text-container-unknown"
      status not in [:unknown, :outdated, :updated] -> "text-container-errored"
      status == :unknown -> "text-container-unknown"
      status == :outdated -> "text-container-outdated"
      status == :updated -> "text-container-updated"
    end
  end

  def container_status_to_icon_name(status) do
    cond do
      status == :new_container -> "hero-plus"
      status not in [:unknown, :outdated, :updated] -> "hero-exclamation-triangle"
      status == :unknown -> "hero-question-mark-circle"
      status == :outdated -> "hero-arrow-down-on-square"
      status == :updated -> "hero-check"
    end
  end

  # Filter out entries that are not supposed to be shown
  # Limit the amount of entries
  defp filter_entries(entries) do
    filtered =
      entries
      |> Enum.reject(fn e -> e.message_id in [:container_logs] end)
      |> Enum.take(@max_entries)

    case length(filtered) == @max_entries do
      true -> filtered ++ [placeholder(:limited_entries)]
      false -> filtered
    end
  end

  defp placeholder(message_id) do
    %{
      id: to_string(message_id),
      entry_data: nil,
      hidden: false,
      message_id: message_id,
      message_data: nil
    }
  end
end
