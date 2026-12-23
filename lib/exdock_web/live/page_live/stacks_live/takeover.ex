defmodule ExdockWeb.StacksLive.Takeover do
  @moduledoc """
  Guides the move of a running stack from another tool to Exdock.

  The approval only appears after a preview, so nobody replaces containers
  without having seen what happens to their data.
  """

  use ExdockWeb, :html

  attr :stack, :map, required: true

  def render(assigns) do
    ~H"""
    <section id="stack-takeover" class="node-card space-y-4 p-4">
      <div>
        <h2 class="text-sm font-semibold text-high-visibility">Take over this stack</h2>
        <p class="mt-1 max-w-2xl text-sm leading-6 text-low-visibility">
          {length(@stack.existing)} {if(length(@stack.existing) == 1, do: "container", else: "containers")} of a stack with this name
          already exist on {@stack.node}. Exdock can continue with them, using the same name and volumes. Turn off automatic
          updates for this stack in Portainer first, so that only one tool manages it.
        </p>
      </div>

      <ul id="stack-takeover-containers" class="divide-y divide-[var(--line-subtle)] rounded-lg border border-primary text-sm">
        <li :for={container <- @stack.existing} class="flex items-baseline gap-3 px-3 py-2">
          <span class="min-w-0 flex-1 truncate text-high-visibility">{container.name}</span>
          <span class="text-xs text-low-visibility">
            {state(container)}
          </span>
        </li>
      </ul>

      <%= cond do %>
        <% @stack.operation == :preview -> %>
          <p class="flex items-center gap-2 text-sm text-mid-visibility">
            <.icon name="hero-arrow-path" class="size-4 text-eye motion-safe:animate-spin" /> Asking Docker Compose
          </p>
        <% match?({:ok, _}, @stack.preview) -> %>
          <.preview stack={@stack} data={elem(@stack.preview, 1)} />
        <% true -> %>
          <p :if={match?({:error, _}, @stack.preview)} id="stack-preview-error" class="stack-notice" data-tone="bad">
            <span class="whitespace-pre-wrap">{elem(@stack.preview, 1)}</span>
          </p>
          <button
            id="stack-preview"
            type="button"
            class="btn-primary px-3 py-1.5 text-xs phx-click-loading:opacity-60"
            phx-click="stack_preview"
            phx-value-id={@stack.id}
          >
            Preview changes
          </button>
      <% end %>
    </section>
    """
  end

  defp preview(assigns) do
    assigns = assign(assigns, storage: assigns.data["storage"] || [], output: actions(assigns.data["output"] || ""))

    ~H"""
    <div id="stack-preview-result" class="space-y-4">
      <div :if={@storage != []} id="stack-preview-storage" class="stack-notice" data-tone="bad">
        <div>
          <p class="font-semibold">Some data would no longer be used</p>
          <p class="mt-1">
            These services would mount something else than today. The current data stays on the node, but the containers would not
            see it. Correct the Compose file, or continue if that is what you want.
          </p>
          <ul class="mt-2 space-y-1 font-mono text-xs">
            <li :for={change <- @storage} class="break-all">
              {change["service"]} {change["target"]}: {change["from"]} → {change["to"] || "nothing"}
            </li>
          </ul>
        </div>
      </div>
      <p :if={@storage == []} id="stack-preview-storage-safe" class="stack-notice" data-tone="good">
        <.icon name="hero-check-circle" class="size-4 shrink-0" />
        <span>Every service keeps the volumes and folders it uses now.</span>
      </p>
      <div>
        <p class="mb-1.5 text-xs text-low-visibility">What Docker Compose would do</p>
        <pre class="stack-code rounded-lg border border-primary" phx-no-format>{@output}</pre>
      </div>
      <div class="flex flex-wrap items-center gap-2">
        <button
          id="stack-take-over"
          type="button"
          class="btn-primary px-3 py-1.5 text-xs phx-click-loading:opacity-60"
          disabled={!@stack.enabled?}
          phx-click="stack_take_over"
          phx-value-id={@stack.id}
        >
          Take over
        </button>
        <button
          id="stack-preview-again"
          type="button"
          class="btn-tertiary px-3 py-1.5 text-xs"
          phx-click="stack_preview"
          phx-value-id={@stack.id}
        >
          Preview again
        </button>
        <p :if={!@stack.enabled?} id="stack-take-over-off" class="text-xs text-low-visibility">
          Turn GitOps on to take over.
        </p>
      </div>
    </div>
    """
  end

  defp state(%{running?: true}), do: "running"
  defp state(%{restart: restart}) when restart in [nil, "", "no", "on-failure"], do: "finished"
  defp state(_container), do: "stopped, and stays stopped"

  defp actions(""), do: "No changes"
  defp actions(output), do: String.replace(output, ~r/^\s*DRY-RUN MODE -\s*/m, "")
end
