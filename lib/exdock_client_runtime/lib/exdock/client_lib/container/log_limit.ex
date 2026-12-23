defmodule Exdock.ClientLib.Container.LogLimit do
  @moduledoc """
  Keeps a log reply small enough for the connection to the server.

  The connection refuses messages above 16 MiB and closes, so very long lines
  must not add up to that. The oldest output is dropped first.
  """

  @max_bytes 4 * 1_024 * 1_024
  @notice "[Exdock] Older lines are left out, because the logs are too large to show.\n"

  @spec newest([String.t()], pos_integer()) :: [String.t()]
  def newest(entries, max_bytes \\ @max_bytes) when is_list(entries) do
    entries |> Enum.reverse() |> take(max_bytes, [])
  end

  defp take([], _left, kept), do: kept
  defp take([entry | older], left, kept) when byte_size(entry) <= left, do: take(older, left - byte_size(entry), [entry | kept])

  # A TTY container sends all of its output as one entry, so cut inside it, too.
  defp take([entry | _older], left, kept) do
    case entry |> binary_part(byte_size(entry), -left) |> :binary.split("\n") do
      [_partial_line, rest] when rest != "" -> [@notice, rest | kept]
      _no_complete_line -> [@notice | kept]
    end
  end
end
