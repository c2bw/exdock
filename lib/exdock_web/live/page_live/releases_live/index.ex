defmodule ExdockWeb.ReleasesLive.Index do
  @moduledoc """
  LiveView for repository release monitoring.

  Release data is fetched by local jobs and broadcast back into this page, where
  it is compared with the versions of the containers that use each repository.
  """

  use ExdockWeb, :live_view

  use ExdockWeb.PageLive.LivePage.Use,
    title: "Releases",
    load: [:repositories, :containers, :images]

  alias Exdock.{Operations, ReadModel}
  alias Exdock.ReadModel.Repository
  alias ExdockWeb.PageLive.Utils.{CommonBroadcastHandler, EventParams, LiveOperation, URLParam}
  alias ExdockWeb.ReleasesLive.{Overview, RepositoryPage}

  def bootstrap_page(params, _session, socket, %{repositories: repositories}) do
    socket
    |> assign(releases_status: :all, releases_query: "", show_prereleases?: false)
    |> setup_socket(Map.get(params, "repository_url", ""), repositories)
    |> assign_repository_data(repositories)
  end

  @spec setup_socket(Phoenix.Socket.t(), String.t(), [Repository.t()]) :: Phoenix.Socket.t()
  defp setup_socket(socket, encoded_repo_url, repositories) when is_list(repositories) do
    encoded_repo_url
    |> URLParam.decode()
    |> case do
      {:invalid, _} ->
        socket
        |> put_flash(:error, "Invalid repository parameter.")
        |> push_navigate(to: "/releases")

      {:ok, ""} ->
        socket

      {:ok, url} ->
        # Check if the repository URL is in the repository catalog.
        Enum.find(repositories, fn %Repository{url: repo_url} -> repo_url == url end)
        |> case do
          nil ->
            # Add flash and redirect to releases page
            socket
            |> put_flash(:warning, "Found no releases for repository #{url}.")
            |> push_navigate(to: "/releases")

          _ ->
            assign(socket, page_repository_url: url)
        end
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.operational_page
      id="releases-index"
      content_id="releases-live-page"
      content_width={:compact}
      context={ExdockWeb.PageLive.LivePage.shell_context(assigns)}
    >
      <:aside>
        <ExdockWeb.ReleasesLive.AsideUserInput.render id="aside-user-input" />
        <ExdockWeb.ReleasesLive.AsideInfo.render
          id="aside-releases-info"
          releases_page_count={@repository_overview.page_counts}
        />
      </:aside>

      <div class="text-high-visibility">
        <%= if assigns[:page_repository_url] do %>
          <RepositoryPage.render
            :if={@page_repository}
            entry={@page_repository}
            show_prereleases?={@show_prereleases?}
            clock_now={@page_clock_now}
          />
        <% else %>
          <Overview.render
            entries={if(never_fetched?(@repositories), do: [], else: @repository_overview.entries)}
            status={@releases_status}
            query={@releases_query}
            clock_now={@page_clock_now}
          />

          <.empty_state
            :if={never_fetched?(@repositories)}
            id="releases-empty"
            icon="hero-rocket-launch"
            title={if(@repositories == [], do: "No repositories tracked yet", else: "No releases fetched yet")}
          >
            <%= if @repositories == [] do %>
              Exdock finds repositories from the images your containers use. Connect a node, or map an image to its repository in Settings.
            <% else %>
              {length(@repositories)} repositories are tracked. Fetch their releases to compare versions.
            <% end %>
            <:action :if={@repositories != []}>
              <button
                id="releases-empty-fetch"
                type="button"
                phx-click="releases_fetch_all"
                class="btn-primary px-3 py-1.5 text-xs phx-click-loading:opacity-60"
              >
                Fetch releases
              </button>
            </:action>
          </.empty_state>
        <% end %>
      </div>
    </Layouts.operational_page>
    """
  end

  def handle_page_broadcast({:repositories, repositories}, socket) when is_list(repositories),
    do: assign_repository_data(socket, repositories)

  # Containers and images decide which version is running.
  def handle_page_broadcast({source, _data} = message, socket) when source in [:containers, :images] do
    socket = CommonBroadcastHandler.handle(message, socket)
    assign_repository_data(socket, socket.assigns.repositories)
  end

  def handle_page_broadcast(_message, _socket), do: :unhandled

  # Handle page specific events
  def handle_page_event("repository_releases_fetch", params, socket) do
    case EventParams.repository(params) do
      {:ok, repository} ->
        LiveOperation.handle(socket, Operations.fetch_repositories([repository]))

      {:error, :invalid_repository} ->
        LiveOperation.invalid(socket, "Invalid releases fetch request")
    end
  end

  def handle_page_event("releases_fetch_all", _params, socket) do
    LiveOperation.handle(socket, Operations.fetch_releases())
  end

  def handle_page_event("releases_filter", %{"status" => status}, socket) do
    case Overview.parse_status(status) do
      {:ok, status} -> assign(socket, :releases_status, status)
      :error -> socket
    end
  end

  def handle_page_event("releases_search", %{"filter" => %{"query" => query}}, socket) when is_binary(query),
    do: assign(socket, :releases_query, query)

  def handle_page_event("releases_toggle_prereleases", _params, socket),
    do: update(socket, :show_prereleases?, &(not &1))

  def handle_page_event("release_repository_change", %{"repository" => url, "new_url" => new_url}, socket)
      when is_binary(new_url) do
    case Enum.find(socket.assigns.repository_overview.entries, &(&1.repository.url == url)) do
      %{images: [_ | _] = images} ->
        LiveOperation.handle(socket, Operations.set_image_repository_urls(Enum.map(images, &{&1, new_url})))

      _missing ->
        LiveOperation.invalid(socket, "Invalid repository change")
    end
  end

  def handle_page_event(_event, _params, _socket), do: :unhandled

  defp assign_repository_data(socket, repositories) when is_list(repositories) do
    overview = ReadModel.repository_overview(repositories, socket.assigns.containers, socket.assigns.images)
    selected_url = Map.get(socket.assigns, :page_repository_url)

    assign(socket,
      repositories: repositories,
      repository_overview: overview,
      page_repository: selected_entry(overview.entries, selected_url, socket.assigns[:page_repository])
    )
  end

  defp never_fetched?(repositories), do: Enum.all?(repositories, &is_nil(&1.page.last_check))

  # Keep showing a repository that stops being tracked while its page is open.
  defp selected_entry(_entries, nil, _previous), do: nil
  defp selected_entry(entries, url, previous), do: Enum.find(entries, previous, &(&1.repository.url == url))
end
