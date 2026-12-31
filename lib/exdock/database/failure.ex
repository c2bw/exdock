defmodule Exdock.Database.Failure do
  @moduledoc """
  Turns errors that the database raises into values.

  A full disk or a locked database makes `Exdock.Repo` raise. Processes that hold
  state in memory call it through `guard/1`, so that they keep running and can try
  again. Other exceptions are programming errors and still raise.
  """

  @type reason :: {:database_unavailable, String.t()}

  @doc "Runs `operation` and returns its value, or an error when the database fails."
  @spec guard((-> value)) :: value | {:error, reason()} when value: term()
  def guard(operation) when is_function(operation, 0) do
    operation.()
  rescue
    # The message alone: the statement is long and helps nobody here.
    error in [Exqlite.Error, DBConnection.ConnectionError] -> {:error, {:database_unavailable, error.message}}
  end
end
