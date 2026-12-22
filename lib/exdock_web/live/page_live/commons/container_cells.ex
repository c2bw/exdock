defmodule ExdockWeb.Commons.ContainerCells do
  @moduledoc "One small square per container, colored by state, with a legend."

  use ExdockWeb, :html

  @states [:problem, :outdated, :updated, :unknown, :stopped]
  @known_image_statuses [:unknown, :outdated, :updated]

  @type state :: :problem | :outdated | :updated | :unknown | :stopped
  @type cell :: %{name: String.t(), state: state()}
  @type size :: :large | :medium | :small | :tiny

  @doc "Builds cells from `{name, core}` pairs. Equal states sit together."
  @spec build(Enumerable.t()) :: [cell()]
  def build(containers) do
    containers
    |> Enum.map(fn {name, core} -> %{name: name, state: state(core)} end)
    |> Enum.sort_by(&{Enum.find_index(@states, fn state -> state == &1.state end), &1.name})
  end

  @spec states() :: [state()]
  def states, do: @states

  @doc "Shrinks the squares as their number grows, so that a full node still fits its card."
  @spec size(non_neg_integer()) :: size()
  def size(count) when count <= 40, do: :medium
  def size(count) when count <= 100, do: :small
  def size(_count), do: :tiny

  @spec state_label(state()) :: String.t()
  def state_label(:problem), do: "need attention"
  def state_label(:outdated), do: "to update"
  def state_label(:updated), do: "up to date"
  def state_label(:unknown), do: "not checked"
  def state_label(:stopped), do: "stopped"

  attr :cells, :list, required: true
  attr :size, :atom, required: true

  def cells(assigns) do
    ~H"""
    <span class="container-cells" data-size={@size} data-role="container-cells" aria-hidden="true">
      <span :for={cell <- @cells} class="container-cell" data-state={cell.state} title={"#{cell.name}: #{state_label(cell.state)}"} />
    </span>
    """
  end

  attr :cells, :list, required: true

  def legend(assigns) do
    counts = Enum.frequencies_by(assigns.cells, & &1.state)
    assigns = assign(assigns, :counts, for(state <- @states, count = counts[state], do: {state, count}))

    ~H"""
    <ul class="flex flex-wrap gap-x-4 gap-y-1 text-xs text-low-visibility" data-role="container-legend">
      <li :for={{state, count} <- @counts} class="inline-flex items-center gap-1.5">
        <span class="container-key" data-state={state} aria-hidden="true" />
        {count} {state_label(state)}
      </li>
    </ul>
    """
  end

  defp state(%{state: %{restarting: true}}), do: :problem
  defp state(%{is_running: false}), do: :stopped
  defp state(%{image_status: status}) when status in @known_image_statuses, do: status
  defp state(_core), do: :problem
end
