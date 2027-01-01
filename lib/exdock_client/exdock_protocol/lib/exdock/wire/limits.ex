defmodule Exdock.Wire.Limits do
  @moduledoc """
  Connection limits shared by the server and its agents.

  NodeWire closes a connection that receives a larger message than its own side
  allows, so both sides must start with the same values.
  """

  alias Exdock.Protocol.StackSpec

  # Room for paths, options, and the command around the files of a stack.
  @envelope_bytes 8 * 1024 * 1024
  @send_timeout_ms :timer.seconds(60)

  @doc "NodeWire's `:limits` option."
  @spec limits() :: NodeWire.limits()
  def limits, do: [max_packet_bytes: StackSpec.max_bytes() + @envelope_bytes]

  @doc "How long one message may take to leave the server, for large stacks on slow networks."
  @spec send_timeout_ms() :: pos_integer()
  def send_timeout_ms, do: @send_timeout_ms
end
