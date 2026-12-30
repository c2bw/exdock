defmodule Exdock.ClientLib.CrashRedaction do
  @moduledoc """
  Describes crashes without the values that caused them.

  The files of a stack arrive decrypted. Exceptions, exit reasons, and stack traces
  can quote any value, so for them only the kind of failure and its place are kept.
  """

  @doc "Keeps the kind of an exit reason and the places in its stack trace."
  @spec reason(term()) :: term()
  def reason({reason, stacktrace}) when is_list(stacktrace), do: {kind(reason), stacktrace(stacktrace)}
  def reason(reason), do: kind(reason)

  @doc "The name of an exception or the first atom of a reason."
  @spec kind(term()) :: atom()
  def kind(reason) when is_atom(reason), do: reason
  def kind(%module{}), do: module
  def kind(reason) when is_tuple(reason) and tuple_size(reason) > 0, do: reason |> elem(0) |> kind()
  def kind(_reason), do: :redacted

  @doc "Replaces the arguments in a stack trace by their number."
  @spec stacktrace(term()) :: Exception.stacktrace()
  def stacktrace(stacktrace) when is_list(stacktrace), do: Enum.flat_map(stacktrace, &entry/1)

  defp entry({module, function, arguments, location}), do: [{module, function, arity(arguments), location(location)}]
  defp entry({function, arguments, location}), do: [{function, arity(arguments), location(location)}]
  defp entry(_not_an_entry), do: []

  defp arity(arguments) when is_list(arguments), do: length(arguments)
  defp arity(arity), do: arity

  defp location(location) when is_list(location), do: Keyword.take(location, [:file, :line])
  defp location(_location), do: []
end
