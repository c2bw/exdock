defmodule ExdockWeb.StacksLive.Overview do
  @moduledoc "All stacks, grouped by the node they run on."

  use ExdockWeb, :html

  import ExdockWeb.StacksLive.Components

  alias ExdockWeb.StacksLive.{Presentation, Repositories}

  @needs_attention [:failed, :retrying, :takeover, :confirm_removal]

  attr :overview, :map, required: true
  attr :forms, :map, required: true
  attr :clock_now, :any, required: true

  def render(assigns) do
    stacks = assigns.overview.stacks

    assigns =
      assign(assigns,
        nodes: stacks |> Enum.group_by(& &1.node) |> Enum.sort(),
        summary: summary(length(stacks), Enum.count(stacks, &(&1.status in @needs_attention)))
      )

    ~H"""
    <header id="stacks-header" class="mb-5 flex flex-wrap items-center gap-3">
      <span class="grid size-10 shrink-0 place-items-center rounded-xl border border-[var(--accent)]/30 bg-[var(--accent-soft)] text-eye">
        <.icon name="hero-rectangle-stack" class="size-5" />
      </span>
      <div class="min-w-0 flex-1">
        <h1 class="text-lg font-semibold tracking-tight text-high-visibility">Stacks</h1>
        <p id="stacks-summary" class="text-sm text-low-visibility">{@summary}</p>
      </div>
      <button
        :if={@overview.sources != []}
        id="stacks-connect"
        type="button"
        class="btn-primary px-3 py-1.5 text-xs"
        phx-click={show_modal("repository-connect-modal")}
      >
        Connect repository
      </button>
    </header>

    <.empty_state
      :if={@overview.sources == []}
      id="stacks-no-repository"
      icon="hero-rectangle-stack"
      title="Run your stacks from Git"
    >
      Connect a repository with your Compose files.
      <%= if @overview.enabled? do %>
        Exdock deploys every commit and keeps your nodes the way Git describes them.
      <% else %>
        Nothing is deployed until you turn GitOps on.
      <% end %>
      <:action>
        <button
          id="stacks-connect-first"
          type="button"
          class="btn-primary px-3 py-1.5 text-xs"
          phx-click={show_modal("repository-connect-modal")}
        >
          Connect repository
        </button>
      </:action>
    </.empty_state>

    <div :if={@overview.sources != []} class="space-y-7">
      <section :for={{node, stacks} <- @nodes} id={"stacks-node-#{node}"} class="space-y-1.5">
        <h2 class="flex items-baseline gap-2 px-1 text-sm font-semibold text-high-visibility">
          {node} <span class="text-xs font-normal tabular-nums text-low-visibility">{length(stacks)}</span>
        </h2>
        <.row :for={stack <- stacks} stack={stack} clock_now={@clock_now} />
      </section>

      <.empty_state
        :if={@nodes == [] and Enum.all?(@overview.sources, &(&1.commit != nil))}
        id="stacks-none-found"
        icon="hero-folder-open"
        title="No stacks found"
      >
        Add a file such as my-node/my-stack/compose.yaml to the repository. The first folder is the name of a node.
      </.empty_state>

      <Repositories.render sources={@overview.sources} forms={@forms} clock_now={@clock_now} />
    </div>

    <Repositories.connect_modal form={@forms.connect} />
    """
  end

  attr :stack, :map, required: true
  attr :clock_now, :any, required: true

  defp row(assigns) do
    ~H"""
    <article id={"stack-#{@stack.id}"} data-role="stack-row" class="node-card stack-row">
      <div class="min-w-0">
        <.link id={"stack-#{@stack.id}-link"} navigate={~p"/stacks/#{@stack.id}"} class="release-row-link">
          {@stack.project}
        </.link>
        <p class="truncate text-xs text-low-visibility" title={Presentation.summary(@stack, @clock_now)}>
          {Presentation.summary(@stack, @clock_now)}
        </p>
      </div>
      <.status_badge id={"stack-#{@stack.id}-status"} stack={@stack} />
      <div class="stack-row-actions"><.main_action prefix="stack" stack={@stack} /></div>
    </article>
    """
  end

  defp summary(0, _attention), do: "Compose stacks deployed from Git"
  defp summary(1, 0), do: "1 stack from Git"
  defp summary(total, 0), do: "#{total} stacks from Git"
  defp summary(total, 1), do: "1 of #{total} needs your attention"
  defp summary(total, attention), do: "#{attention} of #{total} need your attention"
end
