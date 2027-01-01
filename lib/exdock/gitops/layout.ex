defmodule Exdock.GitOps.Layout do
  @moduledoc """
  Finds stacks in a repository laid out as `<node>/<stack>/compose.yaml`.

  A stack that exists but cannot be used is reported in `rejected`. Callers must
  not mistake it for a stack that was deleted from Git. A link or submodule in the
  place of a stack folder is only reported for the stacks in `known`, because any
  other one has nothing to do with Exdock.
  """

  alias Exdock.GitOps.Git
  alias Exdock.NodeId
  alias Exdock.Protocol.StackSpec

  @type found :: %{node: String.t(), project: String.t(), path: String.t(), tree: String.t(), files: [Git.entry()]}
  @type rejected :: %{node: String.t(), project: String.t(), reason: String.t()}
  @type t :: %{stacks: [found()], rejected: [rejected()]}

  @spec read([Git.entry()], [{String.t(), String.t()}]) :: t()
  def read(entries, known \\ []) do
    folders =
      for %{type: :tree} = entry <- entries, [node, project] <- [String.split(entry.path, "/")], do: {node, project, entry}

    contents =
      entries
      |> Enum.reject(&(&1.type == :tree))
      |> Enum.group_by(&(&1.path |> String.split("/") |> Enum.take(2)))

    replaced =
      for %{type: type, path: path} <- entries,
          type in [:link, :submodule],
          [node, project] <- [String.split(path, "/")],
          {node, project} in known,
          do: {:error, %{node: node, project: project, reason: "the folder is a #{describe(type)}, which is not supported"}}

    folders
    |> Enum.map(fn {node, project, folder} -> stack(node, project, folder, Map.get(contents, [node, project], [])) end)
    |> Enum.concat(replaced)
    |> Enum.reduce(%{stacks: [], rejected: []}, fn
      :ignore, acc -> acc
      {:ok, stack}, acc -> %{acc | stacks: [stack | acc.stacks]}
      {:error, rejected}, acc -> %{acc | rejected: [rejected | acc.rejected]}
    end)
    |> Map.new(fn {key, values} -> {key, Enum.reverse(values)} end)
  end

  defp stack(node, project, folder, entries) do
    files = Enum.map(entries, &%{&1 | path: String.replace_prefix(&1.path, folder.path <> "/", "")})

    cond do
      not Enum.any?(files, &(&1.path in StackSpec.compose_files())) -> :ignore
      not NodeId.valid?(node) -> :ignore
      reason = problem(project, files) -> {:error, %{node: node, project: project, reason: reason}}
      true -> {:ok, %{node: node, project: project, path: folder.path, tree: folder.id, files: files}}
    end
  end

  defp problem(project, files) do
    cond do
      not StackSpec.valid_project?(project) ->
        "the folder name may only contain lowercase letters, digits, dashes, and underscores"

      file = Enum.find(files, &(&1.type == :link)) ->
        "#{file.path} is a #{describe(:link)}, which is not supported"

      file = Enum.find(files, &(&1.type == :submodule)) ->
        "#{file.path} is a #{describe(:submodule)}, which is not supported"

      file = Enum.find(files, &(not StackSpec.safe_path?(&1.path))) ->
        "#{inspect(file.path)} is not a supported file name"

      Enum.sum_by(files, & &1.size) > StackSpec.max_bytes() ->
        "its files are larger than #{div(StackSpec.max_bytes(), 1024 * 1024)} MB in total"

      true ->
        nil
    end
  end

  defp describe(:link), do: "symbolic link"
  defp describe(:submodule), do: "submodule"
end
