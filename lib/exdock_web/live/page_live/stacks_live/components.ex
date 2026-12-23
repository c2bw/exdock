defmodule ExdockWeb.StacksLive.Components do
  @moduledoc "Pieces shared by the stack list and the page of one stack."

  use ExdockWeb, :html

  alias ExdockWeb.StacksLive.Presentation

  attr :id, :string, required: true
  attr :stack, :map, required: true

  def status_badge(assigns) do
    {label, tone} = Presentation.status(assigns.stack)
    assigns = assign(assigns, label: label, tone: tone)

    ~H"""
    <span id={@id} class="stack-status" data-tone={@tone} data-status={@stack.status}>
      <span class="stack-status-dot" aria-hidden="true"></span>{@label}
    </span>
    """
  end

  attr :url, :string, required: true
  attr :commit, :string, required: true

  def commit(assigns) do
    assigns = assign(assigns, :href, Presentation.commit_url(assigns.url, assigns.commit))

    ~H"""
    <%= if @href do %>
      <a href={@href} target="_blank" rel="noopener noreferrer" class="stack-commit transition hover:text-eye">
        {Presentation.short(@commit)}
      </a>
    <% else %>
      <span class="stack-commit">{Presentation.short(@commit)}</span>
    <% end %>
    """
  end

  attr :prefix, :string, required: true
  attr :stack, :map, required: true

  @doc "The one action that makes sense in the current state."
  def main_action(assigns) do
    ~H"""
    <%= case available(@stack) do %>
      <% :takeover -> %>
        <.link id={"#{@prefix}-review-#{@stack.id}"} navigate={~p"/stacks/#{@stack.id}"} class="btn-primary px-3 py-1.5 text-xs">
          Review
        </.link>
      <% :confirm_removal -> %>
        <button
          id={"#{@prefix}-release-#{@stack.id}"}
          type="button"
          class="btn-tertiary px-3 py-1.5 text-xs"
          phx-click="stack_release"
          phx-value-id={@stack.id}
        >
          Keep containers
        </button>
        <.confirm_delete
          :if={@stack.enabled?}
          id={"#{@prefix}-remove-#{@stack.id}"}
          event="stack_approve_removal"
          label="Remove"
          question="Remove containers?"
          description={"Remove stack #{@stack.project} from #{@stack.node}"}
          phx-value-id={@stack.id}
        />
      <% :paused -> %>
        <button
          id={"#{@prefix}-resume-#{@stack.id}"}
          type="button"
          class="btn-primary px-3 py-1.5 text-xs phx-click-loading:opacity-60"
          phx-click="stack_pause"
          phx-value-id={@stack.id}
          phx-value-paused="false"
        >
          Resume
        </button>
      <% status when status in [:deploying, :removing, :pending, :drifted] -> %>
        <.icon name="hero-arrow-path" class="size-4 text-eye motion-safe:animate-spin" />
      <% :nothing -> %>
      <% status -> %>
        <button
          id={"#{@prefix}-deploy-#{@stack.id}"}
          type="button"
          class={[
            "px-3 py-1.5 text-xs phx-click-loading:opacity-60",
            if(status in [:failed, :retrying], do: "btn-primary", else: "btn-tertiary")
          ]}
          phx-click="stack_deploy"
          phx-value-id={@stack.id}
        >
          {if(status in [:failed, :retrying], do: "Retry now", else: "Deploy again")}
        </button>
    <% end %>
    """
  end

  attr :id, :string, required: true

  def gitops_off(assigns) do
    ~H"""
    <div id={@id} class="stack-notice mb-5 items-center" data-tone="quiet" role="status">
      <.icon name="hero-pause-circle" class="size-5 shrink-0" />
      <p class="min-w-0 flex-1">
        <span class="font-semibold text-high-visibility">GitOps is off.</span>
        You can connect repositories and look at their stacks. Exdock checks Git and changes containers once you turn it on.
      </p>
      <button
        id={"#{@id}-turn-on"}
        type="button"
        class="btn-primary shrink-0 px-3 py-1.5 text-xs phx-click-loading:opacity-60"
        phx-click="change_user_settings"
        phx-value-key="gitops_enabled"
        phx-value-val="true"
      >
        Turn on
      </button>
    </div>
    """
  end

  defp available(%{status: :waiting_for_node}), do: :nothing

  # Without GitOps there is nothing to deploy, only choices to make.
  defp available(%{enabled?: false, operation: nil, status: status})
       when status not in [:takeover, :confirm_removal, :paused],
       do: :nothing

  defp available(%{status: status}), do: status
end
