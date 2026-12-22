defmodule ExdockWeb.PageLive.StatusModal do
  @moduledoc "Status modal content: one row per kind of job, then recent problems."

  use ExdockWeb, :html

  alias Exdock.Status.Dashboard.Row
  alias ExdockWeb.PageLive.StatusModal.ViewModel

  attr :id, :string, required: true
  attr :dash, :map, required: true
  attr :has_errors, :boolean, required: true
  attr :errors_log, :list, required: true

  def render(assigns) do
    assigns = assign(assigns, :view_model, ViewModel.build(assigns.dash, assigns.has_errors, assigns.errors_log))

    ~H"""
    <div id={@id} class="space-y-5">
      <ul class="modal-card divide-y divide-primary">
        <.check
          title="Nodes"
          icon="hero-server-stack"
          state={nodes_state(@view_model.nodes)}
          summary={if(@view_model.nodes.awaiting?, do: "Waiting for data", else: "All refreshed")}
        >
          <ul :if={@view_model.nodes.awaiting?} class="mt-2 flex flex-wrap gap-1.5">
            <li
              :for={entry <- @view_model.nodes.entries}
              data-state={entry.state}
              class={[
                "rounded-md border border-primary px-2 py-0.5 font-mono text-xs",
                if(entry.state == :error, do: "text-error", else: "text-mid-visibility")
              ]}
            >
              {entry.node}{if(entry.state == :error, do: " failed")}
            </li>
          </ul>
        </.check>

        <.check
          :for={progress <- @view_model.progress}
          title={progress.title}
          icon={progress.icon}
          state={if(progress.active?, do: :working, else: :ok)}
          summary={
            if(progress.active?,
              do: "#{progress.fetched} of #{progress.total} #{progress.unit}",
              else: "Idle"
            )
          }
        >
          <progress
            :if={progress.active?}
            class="status-progress mt-2"
            max={max(progress.total, 1)}
            value={progress.fetched}
            aria-label={progress.title}
          />
        </.check>

        <.check
          :for={group <- @view_model.action_groups}
          title={group.title}
          icon={group.icon}
          state={group_state(group)}
          summary={group_summary(group)}
        >
          <ul :if={!group.empty?} class="mt-2 max-h-56 space-y-1 overflow-y-auto">
            <%= for action <- group.actions, entry <- action.entries do %>
              <li
                data-state={row_state(entry.row)}
                class="flex flex-wrap items-baseline gap-x-3 gap-y-0.5 rounded-lg bg-secondary px-2.5 py-1.5 text-xs"
              >
                <span class="w-16 shrink-0 font-semibold text-low-visibility">{action.label}</span>
                <span class="min-w-0 break-all font-mono font-semibold text-high-visibility">{entry.item}</span>
                <span class="text-low-visibility">on {entry.node}</span>
                <span
                  :if={action.show_message? and status_message(entry.row) != nil}
                  class={["w-full break-words", state_color(row_state(entry.row))]}
                >
                  {status_message(entry.row)}
                </span>
              </li>
            <% end %>
          </ul>
        </.check>
      </ul>

      <section aria-labelledby={@id <> "-problems-title"}>
        <div class="flex min-h-8 items-center justify-between gap-3">
          <h3 id={@id <> "-problems-title"} class="modal-section-title">Recent problems</h3>
          <button
            :if={@view_model.has_errors?}
            id="clear-status-errors"
            type="button"
            class="quiet-button"
            phx-click="clear_errors"
          >
            Clear alerts
          </button>
        </div>

        <p :if={@view_model.errors_log == []} class="mt-1 text-xs text-low-visibility">
          No errors or warnings have been recorded.
        </p>
        <ul
          :if={@view_model.errors_log != []}
          id={@id <> "-problems"}
          class="modal-card mt-2 max-h-72 divide-y divide-primary overflow-y-auto"
        >
          <li :for={{time, message} <- @view_model.errors_log} class="px-3 py-2 text-xs">
            <time class="tabular-nums text-low-visibility">{time}</time>
            <p class="mt-0.5 break-words font-mono leading-5 text-error">{message}</p>
          </li>
        </ul>
      </section>
    </div>
    """
  end

  attr :title, :string, required: true
  attr :icon, :string, required: true
  attr :state, :atom, required: true
  attr :summary, :string, required: true
  slot :inner_block

  defp check(assigns) do
    ~H"""
    <li class="px-4 py-3">
      <div class="flex items-center gap-3">
        <.icon name={@icon} class="size-5 shrink-0 text-low-visibility" />
        <p class="min-w-0 flex-1 text-sm font-semibold text-high-visibility">{@title}</p>
        <p class={["flex items-center gap-1.5 text-xs font-semibold tabular-nums", state_color(@state)]}>
          <.icon name={state_icon(@state)} class={["size-4", @state == :working && "motion-safe:animate-spin"]} />
          {@summary}
        </p>
      </div>
      <div class="ps-8">{render_slot(@inner_block)}</div>
    </li>
    """
  end

  defp nodes_state(%{awaiting?: false}), do: :ok
  defp nodes_state(%{entries: entries}), do: if(Enum.any?(entries, &(&1.state == :error)), do: :error, else: :working)

  defp group_state(%{empty?: true}), do: :ok

  defp group_state(group) do
    states = for action <- group.actions, entry <- action.entries, do: row_state(entry.row)

    cond do
      :error in states -> :error
      :warning in states -> :warning
      true -> :working
    end
  end

  defp group_summary(%{empty?: true}), do: "Idle"

  defp group_summary(group) do
    count = group.actions |> Enum.map(&length(&1.entries)) |> Enum.sum()

    case group_state(group) do
      :working -> "#{count} in progress"
      _attention -> "Needs attention"
    end
  end

  defp row_state(%Row{state: {:error, _error}}), do: :error
  defp row_state(%Row{state: {:warning, _warning}}), do: :warning
  defp row_state(%Row{}), do: :working

  defp state_icon(:ok), do: "hero-check-circle"
  defp state_icon(:working), do: "hero-arrow-path"
  defp state_icon(_attention), do: "hero-exclamation-triangle"

  defp state_color(:ok), do: "text-success-icon"
  defp state_color(:working), do: "text-eye"
  defp state_color(:warning), do: "text-warning"
  defp state_color(:error), do: "text-error"

  defp status_message(%Row{message: {:string, message}}), do: message
  defp status_message(%Row{message: nil}), do: nil
  defp status_message(%Row{message: message}), do: inspect(message)
end
