defmodule ExdockWeb.StacksLive.Repositories do
  @moduledoc "Connected Git repositories and the forms that connect them."

  use ExdockWeb, :html

  import ExdockWeb.StacksLive.Components

  alias ExdockWeb.StacksLive.Presentation

  attr :sources, :list, required: true
  attr :forms, :map, required: true
  attr :clock_now, :any, required: true

  def render(assigns) do
    ~H"""
    <section id="stacks-repositories" class="space-y-1.5" aria-labelledby="stacks-repositories-title">
      <h2 id="stacks-repositories-title" class="px-1 text-sm font-semibold text-high-visibility">Repositories</h2>
      <article :for={source <- @sources} id={"repository-#{source.id}"} class="node-card stack-source">
        <span class="control-icon-tile size-9"><.icon name="hero-code-bracket" class="size-4" /></span>
        <div class="min-w-0">
          <p class="flex min-w-0 flex-wrap items-baseline gap-x-2">
            <span class="truncate font-semibold text-high-visibility" title={source.url}>{source.name}</span>
            <span class="font-mono text-xs text-low-visibility">{source.branch}</span>
          </p>
          <p class="flex min-w-0 items-baseline gap-1.5 text-xs text-low-visibility">
            <%= cond do %>
              <% source.checking? -> %>
                Checking for changes
              <% source.commit -> %>
                <.commit url={source.url} commit={source.commit} />
                <span class="min-w-0 truncate" title={source.commit_title}>{source.commit_title}</span>
                <span class="shrink-0 whitespace-nowrap">checked {Presentation.ago(source.checked_at, @clock_now)}</span>
              <% true -> %>
                Not read yet
            <% end %>
          </p>
        </div>
        <div class="flex flex-wrap items-center justify-end gap-2">
          <button
            id={"repository-#{source.id}-check"}
            type="button"
            class="release-icon-button"
            aria-label={"Check #{source.name} now"}
            title="Check now"
            disabled={source.checking?}
            phx-click="repository_check"
            phx-value-id={source.id}
          >
            <.icon name="hero-arrow-path" class={["size-4", source.checking? && "motion-safe:animate-spin"]} />
          </button>
          <button
            id={"repository-#{source.id}-token"}
            type="button"
            class="release-icon-button"
            aria-label={"Change the access token of #{source.name}"}
            title="Access token"
            phx-click={show_modal("repository-#{source.id}-modal")}
          >
            <.icon name="hero-key" class="size-4" />
          </button>
          <.confirm_delete
            id={"repository-#{source.id}-disconnect"}
            event="repository_disconnect"
            label="Disconnect"
            question="Containers keep running."
            description={"Disconnect #{source.name}"}
            phx-value-id={source.id}
          />
        </div>
        <p :if={source.last_error} id={"repository-#{source.id}-error"} class="stack-notice" data-tone="bad">
          <.icon name="hero-exclamation-triangle" class="size-4 shrink-0" />
          <span>{String.trim_trailing(source.last_error, ".")}. Running stacks are left as they are.</span>
        </p>
        <ul :if={source.problems != []} id={"repository-#{source.id}-problems"} class="stack-notice" data-tone="attention">
          <li :for={problem <- source.problems}>{problem}</li>
        </ul>
        <.token_modal source={source} form={@forms.token} saves={@forms.token_saves} />
      </article>
    </section>
    """
  end

  attr :form, :any, required: true

  def connect_modal(assigns) do
    ~H"""
    <.modal
      id="repository-connect-modal"
      title="Connect repository"
      subtitle="GitHub, GitLab, or any other Git host"
      icon="hero-code-bracket"
      max_width="max-w-xl"
    >
      <.form for={@form} id="repository-connect-form" phx-submit="repository_connect" class="space-y-4">
        <.keep_draft id="repository-connect-fields" saved={@form.errors} class="space-y-4">
          <.input
            field={@form[:url]}
            type="url"
            label="Repository address"
            placeholder="https://github.com/you/homelab.git"
            autocomplete="off"
            required
            bg_color="bg-primary"
            text_color="text-high-visibility"
            custom_classes="px-3 py-2 font-mono text-sm"
            data-modal-focus
          />
          <.input
            field={@form[:branch]}
            type="text"
            label="Branch"
            autocomplete="off"
            required
            bg_color="bg-primary"
            text_color="text-high-visibility"
            custom_classes="px-3 py-2 font-mono text-sm"
          />
          <.credentials form={@form} prefix="connect" />
        </.keep_draft>
        <div class="rounded-lg border border-primary p-3 text-xs leading-5 text-low-visibility">
          Exdock looks for <code class="text-mid-visibility">node-name/stack-name/compose.yaml</code>
          and deploys each stack to the node with that name.
        </div>
        <div class="flex justify-end">
          <button id="repository-connect-submit" type="submit" class="btn-primary px-4 py-2 text-xs">Connect</button>
        </div>
      </.form>
    </.modal>
    """
  end

  defp token_modal(assigns) do
    ~H"""
    <.modal
      id={"repository-#{@source.id}-modal"}
      title="Access token"
      subtitle={@source.name}
      icon="hero-key"
      max_width="max-w-xl"
    >
      <.form
        for={@form}
        id={"repository-#{@source.id}-token-form"}
        phx-submit={"repository_token" |> JS.push() |> hide_modal("repository-#{@source.id}-modal")}
        class="space-y-4"
      >
        <input type="hidden" name="source_id" value={@source.id} />
        <.keep_draft
          id={"repository-#{@source.id}-token-fields"}
          saved={{@saves, @source.username, @source.private?}}
          class="space-y-4"
        >
          <.credentials
            form={@form}
            prefix={"repository-#{@source.id}"}
            username={@source.username}
            stored?={@source.private?}
          />
        </.keep_draft>
        <div class="flex justify-end">
          <button id={"repository-#{@source.id}-token-save"} type="submit" class="btn-primary px-4 py-2 text-xs">
            Save
          </button>
        </div>
      </.form>
    </.modal>
    """
  end

  attr :form, :any, required: true
  attr :prefix, :string, required: true
  attr :username, :string, default: nil
  attr :stored?, :boolean, default: false

  defp credentials(assigns) do
    ~H"""
    <.input
      field={@form[:token]}
      id={@prefix <> "-token-input"}
      type="password"
      value=""
      label="Access token"
      placeholder={if(@stored?, do: "Leave empty to keep the saved token", else: "Not needed for a public repository")}
      autocomplete="new-password"
      bg_color="bg-primary"
      text_color="text-high-visibility"
      custom_classes="px-3 py-2 font-mono text-sm"
    />
    <p class="text-xs leading-5 text-low-visibility">
      Read access is enough: "Contents: read" on GitHub, "read_repository" on GitLab. It is stored encrypted.
    </p>
    <.input
      field={@form[:username]}
      id={@prefix <> "-username-input"}
      value={@username || @form[:username].value}
      type="text"
      label="Username, only if your Git host requires one"
      placeholder="oauth2"
      autocomplete="off"
      bg_color="bg-primary"
      text_color="text-high-visibility"
      custom_classes="px-3 py-2 font-mono text-sm"
    />
    <label :if={@stored?} class="flex items-center gap-2 text-sm text-mid-visibility">
      <input id={@prefix <> "-remove-token-input"} type="checkbox" name="source[remove_token]" value="true" /> Remove the saved token
    </label>
    """
  end
end
