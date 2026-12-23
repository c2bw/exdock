defmodule ExdockWeb.StacksLive.StackPage do
  @moduledoc "State, files, and history of one stack."

  use ExdockWeb, :html

  import ExdockWeb.StacksLive.Components

  alias ExdockWeb.PageLive.Utils.IdUtils
  alias ExdockWeb.StacksLive.{Presentation, Takeover}

  attr :stack, :map, required: true
  attr :files, :list, required: true
  attr :history, :list, required: true
  attr :clock_now, :any, required: true

  def render(assigns) do
    ~H"""
    <header id="stack-header" class="mb-5">
      <.link navigate={~p"/stacks"} class="text-xs text-low-visibility transition hover:text-eye">
        <.icon name="hero-arrow-left" class="size-3" /> All stacks
      </.link>
      <div class="mt-2 flex flex-wrap items-center gap-3">
        <h1 class="min-w-0 truncate text-lg font-semibold tracking-tight text-high-visibility">{@stack.project}</h1>
        <span class="font-mono text-xs text-low-visibility">{@stack.node}</span>
        <.status_badge id="stack-status" stack={@stack} />
        <div class="ml-auto flex items-center gap-2">
          <button
            :if={@stack.status not in [:paused, :confirm_removal, :takeover]}
            id="stack-pause"
            type="button"
            class="btn-tertiary px-3 py-1.5 text-xs"
            phx-click="stack_pause"
            phx-value-id={@stack.id}
            phx-value-paused="true"
          >
            Pause
          </button>
          <.main_action :if={@stack.status != :takeover} prefix="page" stack={@stack} />
        </div>
      </div>
      <p id="stack-summary" class="mt-1 text-sm text-low-visibility">{Presentation.summary(@stack, @clock_now)}</p>
    </header>

    <div class="space-y-6">
      <Takeover.render :if={@stack.status == :takeover} stack={@stack} />

      <section :if={@stack.held != []} id="stack-held" class="space-y-1.5">
        <h2 class="px-1 text-sm font-semibold text-high-visibility">Stopped by you</h2>
        <div :for={held <- @stack.held} class="node-card stack-row">
          <div class="min-w-0">
            <p class="truncate font-semibold text-high-visibility">{held.service}</p>
            <p class="truncate text-xs text-low-visibility">
              {held.container} stays stopped, even when Git changes. Starting it uses the newest version.
            </p>
          </div>
          <span></span>
          <button
            id={"stack-start-#{held.container}"}
            type="button"
            class="btn-primary px-3 py-1.5 text-xs phx-click-loading:opacity-60"
            phx-click="container-start"
            phx-value-node={@stack.node}
            phx-value-container_name={held.container}
          >
            Start
          </button>
        </div>
      </section>

      <section id="stack-version" class="node-card grid gap-4 p-4 sm:grid-cols-3">
        <div>
          <p class="text-xs text-low-visibility">In Git</p>
          <p class="mt-1"><.commit url={@stack.source_url} commit={@stack.commit} /></p>
        </div>
        <div>
          <p class="text-xs text-low-visibility">On the node</p>
          <p id="stack-deployed" class="mt-1 text-sm text-mid-visibility">
            <%= cond do %>
              <% not @stack.deployed? -> %>
                Not deployed yet
              <% @stack.current? -> %>
                Same version
              <% true -> %>
                <.commit url={@stack.source_url} commit={@stack.deployed_commit} />
            <% end %>
          </p>
        </div>
        <div class="min-w-0">
          <p class="text-xs text-low-visibility">Repository</p>
          <p class="mt-1 truncate text-sm text-mid-visibility" title={@stack.path}>{@stack.source_name}/{@stack.path}</p>
        </div>
      </section>

      <section :if={output(@stack) != ""} id="stack-output">
        <details
          id={"stack-#{@stack.id}-output"}
          phx-hook="CollapsibleState"
          class="node-card"
          open={@stack.progress != [] or @stack.last_error != nil}
        >
          <summary class="stack-details-summary">{if(@stack.progress != [], do: "Live output", else: "Last output")}</summary>
          <pre class="stack-code" phx-no-format>{output(@stack)}</pre>
        </details>
      </section>

      <section id="stack-files" class="space-y-1.5">
        <h2 class="px-1 text-sm font-semibold text-high-visibility">Files</h2>
        <details
          :for={file <- @files}
          id={IdUtils.create_id("stack_file_#{@stack.id}_#{file.path}")}
          phx-hook="CollapsibleState"
          data-path={file.path}
          class="node-card"
        >
          <summary class="stack-details-summary font-mono">
            {file.path}
            <span :if={file.encrypted?} data-role="encrypted" class="ml-2 font-sans text-xs text-low-visibility">
              <.icon name="hero-lock-closed" class="size-3" /> encrypted
            </span>
          </summary>
          <pre :if={file.content} class="stack-code" phx-no-format>{file.content}</pre>
          <p :if={!file.content} class="px-4 pb-4 text-xs text-low-visibility">Binary file, {file.size} bytes</p>
        </details>
      </section>

      <section :if={@history != []} id="stack-history" class="space-y-1.5">
        <h2 class="px-1 text-sm font-semibold text-high-visibility">History</h2>
        <ol class="node-card divide-y divide-[var(--line-subtle)]">
          <li :for={entry <- @history} id={"stack-history-#{entry.id}"} class="px-4 py-3">
            <div class="flex flex-wrap items-baseline gap-x-3 text-sm">
              <span class={["font-semibold", if(entry.error, do: "text-container-errored", else: "text-high-visibility")]}>
                {Presentation.reason(entry.reason)}{if(entry.error, do: " failed")}
              </span>
              <.commit :if={entry.commit} url={@stack.source_url} commit={entry.commit} />
              <time class="ml-auto text-xs text-low-visibility" datetime={DateTime.to_iso8601(entry.inserted_at)}>
                {Presentation.ago(entry.inserted_at, @clock_now)}
              </time>
            </div>
            <p :if={entry.error} class="mt-1 whitespace-pre-wrap break-words text-xs text-low-visibility">{entry.error}</p>
            <ul :if={entry.image_changes != []} class="mt-1 space-y-0.5 text-xs text-low-visibility">
              <li :for={change <- entry.image_changes} data-role="image-change" class="flex flex-wrap items-baseline gap-x-2">
                <span class="text-mid-visibility">{change["service"]}</span>
                <span>{change["to_image"]}</span>
                <span class="font-mono" title={change["from_id"]}>{Presentation.short_image(change["from_id"])}</span>
                <.icon name="hero-arrow-right" class="size-3 self-center" />
                <span class="font-mono" title={change["to_id"]}>{Presentation.short_image(change["to_id"])}</span>
              </li>
            </ul>
          </li>
        </ol>
      </section>
    </div>
    """
  end

  defp output(%{progress: [_ | _] = progress}), do: Enum.join(progress, "\n")
  defp output(%{last_error: error, last_output: output}) when output in [nil, ""], do: error || ""
  defp output(%{last_output: output}), do: output
end
