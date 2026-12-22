defmodule ExdockWeb.ReleasesLive.Overview do
  @moduledoc "Every tracked repository, grouped by what its releases mean for your containers."

  use ExdockWeb, :html

  import ExdockWeb.ReleasesLive.Components

  alias ExdockWeb.PageLive.Utils.{IdUtils, URLParam}
  alias ExdockWeb.ReleasesLive.AsideInfo

  @groups [
    {:behind, "Update available", "A newer version than the one you run"},
    {:current, "Up to date", "You run the latest release"},
    {:unknown, "Not compared", "No container uses it, or its image tag does not tell the version"},
    {:no_releases, "No releases found", "Point these to the right repository, or ignore them"}
  ]
  @statuses Map.new(@groups, fn {status, _title, _hint} -> {to_string(status), status} end)

  @spec parse_status(term()) :: {:ok, atom()} | :error
  def parse_status("all"), do: {:ok, :all}
  def parse_status(status), do: Map.fetch(@statuses, status)

  attr :entries, :list, required: true
  attr :status, :atom, required: true
  attr :query, :string, required: true
  attr :clock_now, :any, required: true

  def render(assigns) do
    matching = Enum.filter(assigns.entries, &matches?(&1, String.downcase(String.trim(assigns.query))))
    counts = Enum.frequencies_by(matching, & &1.status)
    groups = for {status, _title, _hint} = group <- @groups, assigns.status in [:all, status], do: group

    assigns =
      assign(assigns,
        by_status: Enum.group_by(matching, & &1.status),
        counts: counts,
        total: length(matching),
        behind: Enum.count(assigns.entries, &(&1.status == :behind)),
        groups: Enum.filter(groups, fn {status, _title, _hint} -> Map.has_key?(counts, status) end),
        filters: [{:all, "All"} | Enum.map(@groups, fn {status, title, _hint} -> {status, title} end)],
        form: to_form(%{"query" => assigns.query}, as: :filter)
      )

    ~H"""
    <section id="releases-overview-header" class="mb-4" aria-labelledby="releases-overview-title">
      <div class="flex items-center gap-3">
        <span class="grid size-10 shrink-0 place-items-center rounded-xl border border-[var(--accent)]/30 bg-[var(--accent-soft)] text-eye">
          <.icon name="hero-rocket-launch" class="size-5" />
        </span>
        <div class="min-w-0">
          <h1 id="releases-overview-title" class="text-lg font-semibold tracking-tight text-high-visibility">Releases</h1>
          <p id="releases-summary" class="text-sm text-low-visibility">{summary(length(@entries), @behind)}</p>
        </div>
      </div>

      <div :if={@entries != []} id="releases-filters" class="mt-4 flex flex-wrap items-center gap-3">
        <.form
          for={@form}
          id="releases-search-form"
          class="w-full sm:w-72"
          phx-change="releases_search"
          phx-submit="releases_search"
        >
          <.input
            type="search"
            field={@form[:query]}
            placeholder="Search repository or container"
            aria-label="Search releases"
            custom_classes="mt-0 h-9 px-3 text-sm text-high-visibility"
            autocomplete="off"
            phx-debounce="150"
          />
        </.form>

        <div class="flex flex-wrap gap-1.5" role="group" aria-label="Filter by status">
          <button
            :for={{status, title} <- @filters}
            id={"releases-filter-#{status}"}
            type="button"
            class="log-filter"
            aria-pressed={to_string(@status == status)}
            phx-click="releases_filter"
            phx-value-status={status}
          >
            {title}
            <span class="ml-1 tabular-nums opacity-75">{if(status == :all, do: @total, else: Map.get(@counts, status, 0))}</span>
          </button>
        </div>
      </div>
    </section>

    <p :if={@entries != [] and @groups == []} id="releases-no-match" class="py-10 text-center text-sm text-low-visibility">
      No repositories match these filters.
    </p>

    <div id="release-groups" class="space-y-6">
      <section
        :for={{status, title, hint} <- @groups}
        id={"releases-group-#{status}"}
        aria-labelledby={"releases-group-#{status}-title"}
      >
        <div class="mb-2 flex flex-wrap items-baseline gap-x-2.5 px-1">
          <h2 id={"releases-group-#{status}-title"} class="text-sm font-semibold text-high-visibility">{title}</h2>
          <span class="text-xs text-low-visibility">{hint}</span>
        </div>
        <div class="space-y-1.5">
          <.row :for={entry <- @by_status[status]} entry={entry} clock_now={@clock_now} />
        </div>
      </section>
    </div>
    """
  end

  attr :entry, :map, required: true
  attr :clock_now, :any, required: true

  defp row(%{entry: %{status: :no_releases}} = assigns) do
    assigns = assign(assigns, id: IdUtils.create_id("release_row_#{assigns.entry.repository.url}"))

    ~H"""
    <article id={@id} data-role="release-row" class="node-card release-row release-row-empty">
      <.provider_icon repository={@entry.repository} />
      <div class="release-row-name">
        <a
          href={@entry.repository.url}
          target="_blank"
          rel="noopener noreferrer"
          class="inline-flex max-w-full items-center gap-1.5 font-semibold text-high-visibility transition hover:text-eye"
        >
          <span class="truncate">{short_label(@entry.repository)}</span>
          <.icon name="hero-arrow-up-right" class="size-3 shrink-0 text-low-visibility" />
        </a>
        <p class="truncate text-xs text-low-visibility">{used_by(@entry)}</p>
      </div>
      <p class="release-row-reason text-xs text-mid-visibility">{reason(AsideInfo.page_state(@entry.repository.page))}</p>
      <div class="release-row-end">
        <button
          :if={@entry.images != []}
          id={@id <> "-change"}
          type="button"
          class="log-filter"
          aria-controls={@id <> "-form"}
          phx-click={JS.toggle(to: "##{@id}-form") |> JS.focus(to: "##{@id}-url")}
        >
          Change address
        </button>
        <.refresh_button id={@id <> "-refresh"} repository={@entry.repository} />
      </div>
      <.form
        :if={@entry.images != []}
        for={%{}}
        id={@id <> "-form"}
        phx-submit={JS.push("release_repository_change") |> JS.hide(to: "##{@id}-form")}
        class="release-row-form hidden"
      >
        <input type="hidden" name="repository" value={@entry.repository.url} />
        <.keep_draft id={@id <> "-field"} saved={@entry.repository.url} class="min-w-0 flex-1">
          <.input
            type="url"
            id={@id <> "-url"}
            name="new_url"
            value=""
            label={"Repository for #{Enum.join(@entry.images, ", ")}"}
            placeholder="https://github.com/organization/project"
            autocomplete="off"
            required
            bg_color="bg-primary"
            text_color="text-high-visibility"
            custom_classes="h-9 px-3 font-mono text-xs"
          />
        </.keep_draft>
        <button id={@id <> "-save"} type="submit" class="btn-primary h-9 px-3 text-xs">Save</button>
      </.form>
    </article>
    """
  end

  defp row(assigns) do
    assigns = assign(assigns, id: IdUtils.create_id("release_row_#{assigns.entry.repository.url}"))

    ~H"""
    <article id={@id} data-role="release-row" class="node-card release-row">
      <.provider_icon repository={@entry.repository} />
      <div class="release-row-name">
        <.link navigate={"/releases/#{URLParam.encode(@entry.repository.url)}"} class="release-row-link">
          {short_label(@entry.repository)}
        </.link>
        <p class="truncate text-xs text-low-visibility">{used_by(@entry)}</p>
      </div>
      <div class="release-row-versions">
        <%= if @entry.status == :behind and running(@entry) != "" do %>
          <span class="truncate text-low-visibility" title={running(@entry)}>{running(@entry)}</span>
          <.icon name="hero-arrow-right" class="size-3.5 shrink-0 text-low-visibility" />
        <% end %>
        <span class={["release-version", @entry.status == :behind && "release-version-new"]} title={@entry.latest.version}>
          {@entry.latest.version}
        </span>
      </div>
      <div class="release-row-end">
        <span class="flex flex-col items-end">
          <span :if={@entry.status == :behind} class="whitespace-nowrap text-xs font-semibold text-container-outdated">
            {newer_label(@entry.newer_count)}
          </span>
          <.published release={@entry.latest} clock_now={@clock_now} />
        </span>
        <.refresh_button id={@id <> "-refresh"} repository={@entry.repository} />
      </div>
    </article>
    """
  end

  defp matches?(_entry, ""), do: true

  defp matches?(entry, query) do
    [entry.repository.label | entry.images ++ Enum.map(entry.containers, & &1.name)]
    |> Enum.any?(&String.contains?(String.downcase(&1), query))
  end

  defp summary(0, _behind), do: "Upstream versions of the projects behind your containers"
  defp summary(1, 0), do: "1 repository tracked, no newer version found"
  defp summary(total, 0), do: "#{total} repositories tracked, no newer versions found"
  defp summary(1, 1), do: "Your 1 tracked repository has a newer version than you run"
  defp summary(total, 1), do: "1 of #{total} repositories has a newer version than you run"
  defp summary(total, behind), do: "#{behind} of #{total} repositories have a newer version than you run"

  defp used_by(%{containers: [], images: []}), do: "Not used by any container"
  defp used_by(%{containers: [], images: images}), do: "No container, image #{Enum.join(images, ", ")}"
  defp used_by(%{containers: containers}), do: containers |> Enum.map(& &1.name) |> Enum.uniq() |> Enum.join(", ")

  defp running(%{containers: containers}) do
    containers |> Enum.filter(&(&1.status == :behind)) |> Enum.map(& &1.tag) |> Enum.uniq() |> Enum.join(", ")
  end

  defp reason(:ok), do: "No releases at this address"
  defp reason(:unknown), do: "Not checked yet"
  defp reason(:not_found), do: "Nothing exists at this address"
  defp reason(:rate_limit), do: "The provider is limiting requests, try again later"
  defp reason(:unsupported), do: "Only GitHub and GitLab are supported"
  defp reason(:error), do: "The last check failed"
end
