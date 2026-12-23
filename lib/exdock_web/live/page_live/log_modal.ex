defmodule ExdockWeb.PageLive.LogModal do
  @moduledoc "Detailed activity log: a timeline that can be narrowed to problems or one node."

  use ExdockWeb, :live_component

  alias ExdockWeb.PageLive.LogModal.{Entry, Timeline}

  @preload_entries_count 60

  @impl true
  def mount(socket), do: {:ok, assign(socket, filters: Timeline.no_filters())}

  @impl true
  def update(%{log: log, render?: render?} = assigns, socket) do
    # Until the modal is opened, only the start of the history is prepared.
    entries = Timeline.entries(if(render?, do: log, else: Enum.take(log, @preload_entries_count)))

    {:ok,
     socket
     |> assign(Map.delete(assigns, :log))
     |> assign(entries: entries, nodes: Timeline.nodes(entries))
     |> assign_items()}
  end

  @impl true
  def handle_event("filter_log_problems", _params, socket) do
    {:noreply, socket |> update(:filters, &%{&1 | problems?: not &1.problems?}) |> assign_items()}
  end

  def handle_event("filter_log_node", %{"node" => node}, socket) do
    node = if node in socket.assigns.nodes, do: node
    {:noreply, socket |> update(:filters, &%{&1 | node: node}) |> assign_items()}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  defp assign_items(socket) do
    items = Timeline.items(socket.assigns.entries, socket.assigns.filters)

    socket
    |> assign(:empty?, items == [])
    |> assign(:node_form, to_form(%{"node" => socket.assigns.filters.node}))
    |> stream(:log_entries, items, reset: true)
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div>
      <div class="mb-4 flex flex-wrap items-center gap-2">
        <button
          id="log-filter-problems"
          type="button"
          class="log-filter"
          aria-pressed={to_string(@filters.problems?)}
          phx-click="filter_log_problems"
          phx-target={@myself}
        >
          Problems only
        </button>
        <.form
          :if={@nodes != []}
          for={@node_form}
          id="log-filter-node-form"
          class="log-filter-select"
          phx-change="filter_log_node"
          phx-target={@myself}
        >
          <.input
            type="select"
            field={@node_form[:node]}
            id="log-filter-node"
            aria-label="Node"
            prompt="All nodes"
            options={@nodes}
            bg_color="bg-primary"
            text_color="text-high-visibility"
          />
        </.form>
      </div>

      <p :if={@empty?} id="log-modal-empty" class="py-8 text-center text-sm text-low-visibility">
        {if(@filters == Timeline.no_filters(), do: "Nothing has happened yet.", else: "No activity matches these filters.")}
      </p>

      <ol id="log-modal-entries" phx-update="stream">
        <Entry.render :for={{id, item} <- @streams.log_entries} id={id} item={item} />
      </ol>
    </div>
    """
  end
end
