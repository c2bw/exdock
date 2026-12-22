defmodule ExdockWeb.ContainersLive.ContainerFilter do
  @moduledoc "Narrows grouped container rows by state and free text."

  alias ExdockWeb.ContainersLive.ContainerGroups

  @states [
    {"all", "All"},
    {"outdated", "Updates"},
    {"unknown", "Unknown / errored"},
    {"ok", "Up to date"},
    {"stopped", "Stopped"}
  ]
  @groups %{"outdated" => :outdated, "unknown" => :unknown, "ok" => :ok, "stopped" => :stopped}

  @spec valid_state?(term()) :: boolean()
  def valid_state?(state), do: List.keymember?(@states, state, 0)

  @doc "State options with the number of containers each one would show."
  @spec options(ContainerGroups.t(), String.t()) :: [%{value: String.t(), label: String.t(), count: non_neg_integer()}]
  def options(groups, query) do
    matching = narrow(groups, "all", query)

    for {value, label} <- @states do
      %{value: value, label: label, count: matching |> select(value) |> count()}
    end
  end

  @spec narrow(ContainerGroups.t(), String.t(), String.t()) :: ContainerGroups.t()
  def narrow(groups, state, query) do
    needle = query |> String.trim() |> String.downcase()

    groups
    |> select(state)
    |> Map.new(fn {group, rows} -> {group, Enum.filter(rows, &matches?(&1, needle))} end)
  end

  @spec count(ContainerGroups.t()) :: non_neg_integer()
  def count(groups), do: groups |> Map.values() |> Enum.map(&length/1) |> Enum.sum()

  defp select(groups, "all"), do: groups

  defp select(groups, state) do
    selected = Map.fetch!(@groups, state)
    Map.new(groups, fn {group, rows} -> {group, if(group == selected, do: rows, else: [])} end)
  end

  defp matches?(_row, ""), do: true

  defp matches?({key, core, _extended}, needle) do
    Enum.any?([key.name, core.stack_name, core.image_tag], fn value ->
      is_binary(value) and String.contains?(String.downcase(value), needle)
    end)
  end
end
