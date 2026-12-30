defmodule Exdock.ClientLib.Memory do
  @moduledoc """
  Returns the memory of a large message once it was handled.

  A stack arrives as one message of up to `StackSpec.max_bytes/0`. Every process
  that passed it on keeps it alive until its own next garbage collection, which can
  take hours on a quiet agent. An agent has few and small processes, so collecting
  all of them is cheap and covers the ones of libraries, too.
  """

  @spec release() :: :ok
  def release, do: Enum.each(Process.list(), &:erlang.garbage_collect/1)
end
