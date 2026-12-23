defmodule Exdock.GitOps.Sync do
  @moduledoc """
  Copies the newest commit of a repository into the database.

  A failed download changes nothing except the source's error message.
  """

  alias Exdock.GitOps.{Git, Layout, Source, Store}
  alias Exdock.Protocol.StackSpec

  @spec run(Source.t()) :: {:ok, Source.t()} | {:error, String.t()}
  def run(%Source{} = source) do
    with {:ok, checkout} <- Git.fetch(source),
         layout = Layout.read(checkout.entries),
         {:ok, stacks} <- load_changed(checkout, layout.stacks, Store.trees(source)) do
      Store.apply_checkout(source, checkout, stacks, layout.rejected)
    else
      {:error, reason} ->
        Store.record_source_error(source, reason)
        {:error, reason}
    end
  end

  # Unchanged stacks keep the files that are already stored.
  defp load_changed(checkout, stacks, known) do
    Exdock.Result.traverse(stacks, fn stack ->
      if known[{stack.node, stack.project}] == stack.tree do
        {:ok, %{stack | files: :unchanged}}
      else
        with {:ok, files} <- Exdock.Result.traverse(stack.files, &load_file(checkout.directory, &1)),
             do: {:ok, %{stack | files: files}}
      end
    end)
  end

  defp load_file(directory, entry) do
    with {:ok, content} <- Git.read_blob(directory, entry.id),
         do: {:ok, StackSpec.file(entry.path, content, executable: entry.mode == "100755")}
  end
end
