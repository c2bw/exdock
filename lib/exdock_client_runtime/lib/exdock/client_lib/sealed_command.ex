defmodule Exdock.ClientLib.SealedCommand do
  @moduledoc """
  Keeps the arguments of a command out of logs and crash reports.

  The files of a stack arrive decrypted. When a process crashes, its last message, its
  state, and the arguments in the stack trace are logged. Of a sealed command, these
  only show the ID and the kind.
  """

  @derive {Inspect, only: [:id, :kind]}
  @enforce_keys [:id, :kind, :payload]
  defstruct [:id, :kind, :payload]

  @type t :: %__MODULE__{id: String.t(), kind: String.t(), payload: map()}

  @spec new(map()) :: t()
  def new(%{"id" => id, "kind" => kind} = command), do: %__MODULE__{id: id, kind: kind, payload: command}
end
