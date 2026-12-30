defmodule Exdock.TestSupport.FailingStackExecutor do
  @moduledoc "Fails with the files of a stack in the exception, its stack trace, or the exit reason."

  def execute(%{"id" => "raise", "args" => [%{"files" => files}]}), do: raise("cannot handle #{inspect(files)}")
  def execute(%{"id" => "function_clause", "args" => [spec]}), do: only_atoms(spec)
  def execute(%{"id" => "exit", "args" => [spec]}), do: exit({:failed, spec})
  def execute(%{"id" => "container", "args" => [_id]}), do: raise("container is gone")

  defp only_atoms(value) when is_atom(value), do: value
end
