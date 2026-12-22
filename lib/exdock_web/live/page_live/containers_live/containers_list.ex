defmodule ExdockWeb.ContainersLive.ContainersList do
  use ExdockWeb, :live_component
  alias ExdockWeb.ContainersLive.{ContainerFilter, ContainerGroups}
  alias ExdockWeb.PageLive.Utils.LiveOperation

  @impl true
  def mount(socket) do
    {:ok, assign(socket, state: "all", query: "", filter_form: filter_form(""))}
  end

  @impl true
  def update(%{containers_revision: revision} = assigns, socket) do
    containers_changed? = socket.assigns[:containers_revision] != revision
    socket = assign(socket, Map.drop(assigns, [:containers, :containers_extended]))

    if containers_changed? do
      all_groups = ContainerGroups.build(assigns.containers, assigns.containers_extended)
      {:ok, socket |> assign(:all_groups, all_groups) |> apply_filter()}
    else
      {:ok, socket}
    end
  end

  @impl true
  def handle_event("filter_query", %{"filter" => %{"query" => query}}, socket) when is_binary(query) do
    {:noreply, socket |> assign(query: query, filter_form: filter_form(query)) |> apply_filter()}
  end

  def handle_event("filter_state", %{"state" => state}, socket) do
    if ContainerFilter.valid_state?(state),
      do: {:noreply, socket |> assign(:state, state) |> apply_filter()},
      else: {:noreply, LiveOperation.invalid_component(socket)}
  end

  def handle_event("clear_filters", _params, socket) do
    {:noreply, socket |> assign(state: "all", query: "", filter_form: filter_form("")) |> apply_filter()}
  end

  def handle_event(_event, _params, socket), do: {:noreply, LiveOperation.invalid_component(socket)}

  # Tables re-stream their rows only when this revision changes, so it has to
  # cover the filter as well as the container projection.
  defp apply_filter(%{assigns: %{all_groups: all, state: state, query: query}} = socket) do
    groups = ContainerFilter.narrow(all, state, query)

    assign(socket,
      groups: groups,
      state_options: ContainerFilter.options(all, query),
      total_count: ContainerFilter.count(all),
      visible_count: ContainerFilter.count(groups),
      rows_revision: {socket.assigns.containers_revision, state, query}
    )
  end

  defp filter_form(query), do: to_form(%{"query" => query}, as: :filter)

  @impl true
  def render(assigns) do
    ~H"""
    <div id={@id} class="space-y-3">
      <div :if={@total_count > 0} id="container-filters" class="flex flex-wrap items-center gap-3">
        <.form
          for={@filter_form}
          id="container-filter-form"
          class="w-full sm:w-72"
          phx-change="filter_query"
          phx-submit="filter_query"
          phx-target={@myself}
        >
          <.input
            type="search"
            field={@filter_form[:query]}
            placeholder="Search name, stack, or image"
            aria-label="Search containers"
            custom_classes="mt-0 h-9 px-3 text-sm text-high-visibility"
            autocomplete="off"
            phx-debounce="150"
          />
        </.form>

        <div class="flex flex-wrap gap-1" role="group" aria-label="Filter by state">
          <button
            :for={option <- @state_options}
            id={"container-filter-#{option.value}"}
            type="button"
            class="filter-chip"
            phx-click="filter_state"
            phx-value-state={option.value}
            phx-target={@myself}
            aria-pressed={to_string(option.value == @state)}
          >
            {option.label} <span class="tabular-nums opacity-75">{option.count}</span>
          </button>
        </div>
      </div>

      <.empty_state :if={@total_count == 0} id="no-containers" icon="hero-cube" title="No containers on this node">
        Containers appear here after they are created on the host and the node refreshes.
      </.empty_state>

      <.empty_state
        :if={@total_count > 0 and @visible_count == 0}
        id="no-matching-containers"
        icon="hero-magnifying-glass"
        title="No containers match"
      >
        Nothing on this node fits the current search and state.
        <:action>
          <button
            id="clear-container-filters"
            type="button"
            class="btn-primary px-3 py-1.5 text-xs"
            phx-click="clear_filters"
            phx-target={@myself}
          >
            Clear filters
          </button>
        </:action>
      </.empty_state>

      <div class={["node-containers-list min-w-full", @visible_count == 0 && "hidden"]}>
        <div class="flex min-w-max flex-col">
          <.live_component
            module={ExdockWeb.ContainersLive.ContainersTable}
            id={"unkORerr"<> @id}
            active_modal_id={assigns[:active_modal_id]}
            outerdivclass="container-group container-group--unknown grow"
            headlinetext="unknown / errored"
            containers={@groups.unknown}
            nodename={@nodename}
            is_outdated={false}
            is_running={true}
            repositories={@repositories}
            clock_now={@clock_now}
            containers_revision={@rows_revision}
          />
          <.live_component
            module={ExdockWeb.ContainersLive.ContainersTable}
            id={"outdated"<> @id}
            active_modal_id={assigns[:active_modal_id]}
            outerdivclass="container-group container-group--outdated grow"
            headlinetext="outdated"
            containers={@groups.outdated}
            nodename={@nodename}
            is_outdated={true}
            is_running={true}
            repositories={@repositories}
            clock_now={@clock_now}
            containers_revision={@rows_revision}
          />
          <.live_component
            module={ExdockWeb.ContainersLive.ContainersTable}
            id={"ok"<> @id}
            active_modal_id={assigns[:active_modal_id]}
            outerdivclass="container-group container-group--updated grow"
            headlinetext="ok"
            containers={@groups.ok}
            nodename={@nodename}
            is_outdated={false}
            is_running={true}
            repositories={@repositories}
            clock_now={@clock_now}
            containers_revision={@rows_revision}
          />
          <.live_component
            module={ExdockWeb.ContainersLive.ContainersTable}
            id={"not_running"<> @id}
            active_modal_id={assigns[:active_modal_id]}
            outerdivclass="container-group container-group--stopped grow"
            headlinetext="not running"
            containers={@groups.stopped}
            nodename={@nodename}
            is_outdated={false}
            is_running={false}
            repositories={@repositories}
            clock_now={@clock_now}
            containers_revision={@rows_revision}
          />
        </div>
      </div>
    </div>
    """
  end
end
