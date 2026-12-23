defmodule ExdockWeb.ContainersPriorities.Containers do
  use ExdockWeb, :live_component
  alias Exdock.ReadModel.Container
  alias ExdockWeb.ContainerPolicyControls
  alias ExdockWeb.PageLive.Utils.{ContainerSettingsEvents, IdUtils, LiveOperation}
  alias ExdockWeb.Presentation.Container, as: ContainerPresentation

  @impl true
  def render(assigns) do
    ~H"""
    <div class="space-y-4">
      <header class="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h1 class="text-lg font-semibold tracking-tight text-high-visibility">Container priorities</h1>
          <p class="text-sm text-low-visibility">
            Automation updates containers above a chosen priority. {@custom_priorities_count} differ from the default of 3.
          </p>
        </div>

        <button
          id="toggle-default-priorities"
          type="button"
          class="filter-chip"
          phx-click="toggle_default_priorities_visibility"
          phx-target={@myself}
          aria-pressed={to_string(@hide_default)}
        >
          Only custom priorities
        </button>
      </header>

      <.empty_state
        :if={@visible_count == 0}
        id="no-priorities"
        icon="hero-adjustments-horizontal"
        title={if(@container_rows == [], do: "No containers yet", else: "Every container uses the default")}
      >
        {if(@container_rows == [],
          do: "Connect a node to set priorities for its containers.",
          else: "Show all containers to give one a different priority."
        )}
      </.empty_state>

      <div class={["overflow-x-auto rounded-xl border border-secondary bg-primary-lighter", @visible_count == 0 && "hidden"]}>
        <table class="w-full text-left text-sm">
          <thead class="border-b border-secondary text-xs text-low-visibility">
            <tr>
              <th class="px-4 py-2.5 font-semibold">Container</th>
              <th class="px-4 py-2.5 font-semibold max-sm:hidden">Node</th>
              <th class="w-40 px-4 py-2.5 text-center font-semibold">Priority</th>
            </tr>
          </thead>

          <tbody id="priority-container-rows" phx-update="stream" class="divide-y divide-primary">
            <%= for {id, row} <- @streams.containers do %>
              <.row id={id} node={row.node} name={row.name} priority={row.priority} target={@myself} />
            <% end %>
          </tbody>
        </table>
      </div>
    </div>
    """
  end

  defp row(assigns) do
    ~H"""
    <tr id={@id} class="transition-colors bg-hover">
      <td class="px-4 py-2 font-mono font-semibold text-high-visibility [overflow-wrap:anywhere]">
        {@name}
        <span class="block text-xs font-normal text-low-visibility sm:hidden">{@node}</span>
      </td>
      <td class="px-4 py-2 font-mono text-xs text-low-visibility max-sm:hidden">{@node}</td>
      <td class="px-4 py-2">
        <ContainerPolicyControls.priority_stepper
          id={@id <> "-priority"}
          node={@node}
          container={@name}
          priority={@priority}
          value_class={ContainerPresentation.priority_class(@priority)}
          target={@target}
        />
      </td>
    </tr>
    """
  end

  defp container_rows(core_map) do
    Enum.reduce(core_map, [], fn {node, node_map}, acc ->
      Enum.reduce(node_map, acc, fn container_entry, acc ->
        {name, priority} = container_priority(container_entry)

        [
          %{
            id: IdUtils.create_id("priority-container-#{node}-#{name}"),
            node: node,
            name: name,
            priority: priority
          }
          | acc
        ]
      end)
    end)
    |> Enum.sort_by(&{&1.node, &1.name})
  end

  defp container_priority(%{name: name} = container), do: {name, Container.priority(container)}

  defp stream_visible_rows(%{assigns: %{container_rows: rows, hide_default: hide_default}} = socket) do
    visible = visible_rows(rows, hide_default)

    socket
    |> assign(:visible_count, length(visible))
    |> stream(:containers, visible, reset: true)
  end

  defp visible_rows(rows, true = _hide_default), do: Enum.reject(rows, &(&1.priority == 3))
  defp visible_rows(rows, false = _hide_default), do: rows

  @impl true
  def update(%{containers: containers} = assigns, socket) do
    hide_default = socket.assigns[:hide_default] || false
    rows = container_rows(containers)

    socket =
      socket
      |> assign(Map.drop(assigns, [:containers]))
      |> assign(
        hide_default: hide_default,
        container_rows: rows,
        custom_priorities_count: Enum.count(rows, &(&1.priority != 3))
      )
      |> stream_visible_rows()

    {:ok, socket}
  end

  @impl true
  def handle_event("change_priority", params, socket) do
    result = ContainerSettingsEvents.change_priority(params)
    {:noreply, ContainerSettingsEvents.apply_priority_result(socket, result)}
  end

  def handle_event("toggle_default_priorities_visibility", _, socket) do
    hide_default = !socket.assigns.hide_default

    socket =
      socket
      |> assign(:hide_default, hide_default)
      |> stream_visible_rows()

    {:noreply, socket}
  end

  def handle_event(_event, _params, socket), do: {:noreply, LiveOperation.invalid_component(socket)}
end
