defmodule ExdockWeb.PageLive.Status do
  @moduledoc """
  Compact job status indicator shown in the navbar of operational pages.

  Status data is supplied by server logging broadcasts; this component focuses
  on rendering active, finished, and failed job states consistently. The latest
  job is spelled out only while something is running or needs attention.
  """

  use ExdockWeb, :html
  alias Exdock.ReadModel.Status

  attr :id, :string, required: true
  attr :status, :map, required: true

  def render(assigns) do
    active_jobs = Status.active_job_count(assigns.status)
    has_errors = Status.errors?(assigns.status)

    assigns =
      assign(assigns,
        active_jobs: active_jobs,
        has_errors: has_errors,
        presentation: status_presentation(active_jobs, has_errors)
      )

    ~H"""
    <div id="cluster-status-bar" class="min-w-0" aria-live="polite">
      <button
        id="cluster-status-button"
        type="button"
        class={[
          "flex h-8 min-w-0 cursor-pointer items-center gap-2 rounded-lg border px-2.5 text-xs font-semibold transition-colors duration-150 hover:border-[var(--accent)]",
          @presentation.surface
        ]}
        phx-click={show_modal("status-component-modal")}
        aria-haspopup="dialog"
        aria-label={"System status: #{@presentation.label}. Open details"}
        title={"#{@status.latest_job}: #{@status.latest_job_message}"}
        data-status={@presentation.state}
      >
        <span class="relative shrink-0">
          <.icon
            name={@presentation.icon}
            class={["size-4", @presentation.state == :working && "motion-safe:animate-spin"]}
          />
          <span
            :if={@active_jobs > 0}
            class={["absolute -right-1 -top-1 size-2 rounded-full", @presentation.indicator]}
          />
        </span>
        <span class={["hidden whitespace-nowrap sm:inline", @presentation.text]}>{@presentation.label}</span>
        <span
          :if={@presentation.state != :ready}
          class="hidden max-w-72 truncate font-mono font-medium text-mid-visibility xl:inline"
        >
          {@status.latest_job}: {@status.latest_job_message}
        </span>
        <span :if={@active_jobs > 0} class="tabular-nums" aria-label={"#{@active_jobs} active jobs"}>
          {@active_jobs}
        </span>
      </button>
    </div>
    """
  end

  @doc """
  Renders the detailed status dialog.

  It lives outside the navbar because the navbar's backdrop filter would
  otherwise become the containing block of the fixed dialog.
  """
  attr :status, :map, required: true

  def dialog(assigns) do
    ~H"""
    <.modal
      id="status-component-modal"
      title="System status"
      subtitle="What Exdock is doing right now, and anything that went wrong."
      icon="hero-signal"
      max_width="max-w-2xl"
    >
      <ExdockWeb.PageLive.StatusModal.render
        id="status-component-modal-lc"
        dash={@status.dash}
        has_errors={Status.errors?(@status)}
        errors_log={@status.errors}
      />
    </.modal>
    """
  end

  defp status_presentation(_active_jobs, true) do
    %{
      state: :attention,
      label: "Needs attention",
      icon: "hero-exclamation-triangle",
      surface: "border-red-500/30 bg-red-500/10 text-error",
      text: "text-error",
      indicator: "bg-red-500"
    }
  end

  defp status_presentation(active_jobs, false) when active_jobs > 0 do
    %{
      state: :working,
      label: "Working",
      icon: "hero-arrow-path",
      surface: "border-blue-500/40 bg-blue-500/15 text-blue-700 dark:text-blue-400",
      text: "text-blue-700 dark:text-blue-400",
      indicator: "bg-blue-500"
    }
  end

  defp status_presentation(_active_jobs, false) do
    %{
      state: :ready,
      label: "Ready",
      icon: "hero-check-circle",
      surface: "border-[var(--accent)]/25 bg-[var(--accent-soft)] text-eye",
      text: "text-high-visibility",
      indicator: "bg-[var(--accent)]"
    }
  end
end
