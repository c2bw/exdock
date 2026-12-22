defmodule ExdockWeb.ReleasesLive.RepositoryPage do
  @moduledoc "The versions you run of one project and the timeline of its releases."

  use ExdockWeb, :html

  import ExdockWeb.ReleasesLive.Components

  alias ExdockWeb.PageLive.Utils.{IdUtils, URLParam}

  attr :entry, :map, required: true
  attr :show_prereleases?, :boolean, required: true
  attr :clock_now, :any, required: true

  def render(assigns) do
    %{releases: releases} = assigns.entry
    {prereleases, stable} = Enum.split_with(releases, &(&1.prerelease? and not &1.latest? and &1.running == []))

    assigns =
      assign(assigns,
        prerelease_count: length(prereleases),
        rows: if(assigns.show_prereleases?, do: releases, else: stable)
      )

    ~H"""
    <div id="repository-release-history" class="flex flex-col gap-4">
      <section
        id="release-history-header"
        class="rounded-xl border border-secondary bg-primary-lighter px-4 py-4 sm:px-5"
        aria-labelledby="release-history-title"
      >
        <div class="flex items-center gap-3">
          <.link navigate="/releases" class="release-icon-button" aria-label="Back to all releases">
            <.icon name="hero-arrow-left" class="size-4" />
          </.link>
          <span class="release-history-icon"><.provider_icon repository={@entry.repository} /></span>
          <div class="min-w-0 flex-1">
            <h1 id="release-history-title" class="text-lg font-semibold leading-6 tracking-tight text-high-visibility">
              <a
                href={@entry.repository.url}
                target="_blank"
                rel="noopener noreferrer"
                class="inline-flex max-w-full items-center gap-1.5 transition hover:text-eye"
              >
                <span class="min-w-0 break-words">{short_label(@entry.repository)}</span>
                <.icon name="hero-arrow-up-right" class="size-3.5 shrink-0 text-low-visibility" />
              </a>
            </h1>
            <.checked page={@entry.repository.page} clock_now={@clock_now} />
          </div>
          <.refresh_button id="release-history-refresh" repository={@entry.repository} />
        </div>

        <div id="release-running" class="mt-4 border-t border-secondary pt-3">
          <p class={[
            "text-sm font-semibold",
            if(@entry.status == :behind, do: "text-container-outdated", else: "text-high-visibility")
          ]}>
            {headline(@entry)}
          </p>
          <ul :if={@entry.containers != []} class="mt-2 flex flex-wrap gap-2">
            <li :for={container <- @entry.containers}>
              <.link
                navigate={~p"/containers/#{URLParam.encode(container.node)}"}
                class="release-container"
                title={"#{container.name} on #{container.node}"}
              >
                <span class={["size-2 shrink-0 rounded-full", dot(container.status)]}></span>
                <span class="truncate font-semibold text-high-visibility">{container.name}</span>
                <span class="truncate font-mono text-low-visibility">{container.tag}</span>
                <span class="sr-only">{status_label(container.status)}</span>
              </.link>
            </li>
          </ul>
        </div>
      </section>

      <.empty_state
        :if={@entry.releases == []}
        id="release-history-empty"
        icon="hero-tag"
        title="No releases found"
      >
        This project has no releases Exdock can read. Refresh to check again.
      </.empty_state>

      <section :if={@entry.releases != []} aria-labelledby="release-timeline-title">
        <div class="mb-2 flex min-h-8 flex-wrap items-center justify-between gap-2 px-1">
          <h2 id="release-timeline-title" class="text-sm font-semibold text-high-visibility">
            {length(@rows)} releases <span class="ml-1 text-xs font-normal text-low-visibility">newest first</span>
          </h2>
          <button
            :if={@prerelease_count > 0}
            id="release-prerelease-toggle"
            type="button"
            class="log-filter"
            aria-pressed={to_string(@show_prereleases?)}
            phx-click="releases_toggle_prereleases"
          >
            Show {@prerelease_count} pre-releases
          </button>
        </div>

        <div id="release-history-items" class="release-timeline">
          <.item :for={row <- @rows} row={row} clock_now={@clock_now} />
        </div>
      </section>
    </div>
    """
  end

  attr :row, :map, required: true
  attr :clock_now, :any, required: true

  defp item(assigns) do
    %{release: release} = assigns.row
    assigns = assign(assigns, release: release, key: "#{release.repository}_#{release.version}")

    ~H"""
    <article
      id={IdUtils.create_id("#{@key}_history_item")}
      data-role="release-history-item"
      class={["release-item", @row.newer? && "release-item-newer", @row.running != [] && "release-item-running"]}
    >
      <span class="release-item-dot" aria-hidden="true"></span>
      <details
        id={IdUtils.create_id("#{@key}_details")}
        phx-hook="CollapsibleState"
        open={@row.latest?}
        class="group/notes"
      >
        <summary class="release-item-summary">
          <span class="break-all font-mono text-sm font-bold text-high-visibility">{@release.version}</span>
          <span :if={@row.latest?} class="release-badge release-badge-accent">Latest</span>
          <span :if={@row.running != []} class="release-badge release-badge-running" title={names(@row.running)}>You run this</span>
          <span :if={@row.newer? and not @row.latest?} class="release-badge">Newer</span>
          <span :if={@row.prerelease?} class="release-badge">Pre-release</span>
          <span class="ml-auto flex items-center gap-3">
            <.published release={@release} clock_now={@clock_now} />
            <.icon name="hero-chevron-down" class="size-4 text-low-visibility transition-transform group-open/notes:rotate-180" />
          </span>
        </summary>
        <div class="release-item-notes">
          <article :if={@release.html_description != ""} class="release-markdown" data-role="release-markdown">
            {raw(@release.html_description)}
          </article>
          <p :if={@release.html_description == ""} class="text-sm text-low-visibility">This release has no notes.</p>
          <a
            href={@release.release_url}
            target="_blank"
            rel="noopener noreferrer"
            class="mt-4 inline-flex items-center gap-1.5 text-xs font-semibold text-eye transition hover:underline"
          >
            Open release page <.icon name="hero-arrow-up-right" class="size-3" />
          </a>
        </div>
      </details>
    </article>
    """
  end

  defp headline(%{latest: nil}), do: "There is nothing to compare your containers with yet"
  defp headline(%{containers: [], latest: latest}), do: "Latest version is #{latest.version}. No container uses this project"
  defp headline(%{status: :current, latest: latest}), do: "You run the latest version, #{latest.version}"

  defp headline(%{status: :behind, newer_count: 0, latest: latest}),
    do: "Your image has an update. Latest version is #{latest.version}"

  defp headline(%{status: :behind, newer_count: count, latest: latest}),
    do: "#{newer_label(count)} than you run. Latest version is #{latest.version}"

  defp headline(%{latest: latest}), do: "Latest version is #{latest.version}. Your image tags do not tell which version you run"

  defp names(containers), do: Enum.map_join(containers, ", ", & &1.name)

  defp dot(:behind), do: "bg-[var(--status-warning)]"
  defp dot(:current), do: "bg-[var(--status-success)]"
  defp dot(:unknown), do: "bg-[var(--status-neutral)]"

  defp status_label(:behind), do: "update available"
  defp status_label(:current), do: "up to date"
  defp status_label(:unknown), do: "not compared"
end
