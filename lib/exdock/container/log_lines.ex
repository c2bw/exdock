defmodule Exdock.Container.LogLines do
  @moduledoc "How many of the newest log lines can be read from a container at once."

  @default 100
  @max 5_000

  @spec default() :: pos_integer()
  def default, do: @default

  @spec max() :: pos_integer()
  def max, do: @max

  @spec valid?(term()) :: boolean()
  def valid?(lines), do: is_integer(lines) and lines in 1..@max
end
