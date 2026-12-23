defmodule Exdock.Protocol.Command.StackRemove do
  @moduledoc "Validated stack removal command."
  @enforce_keys [:id, :project]
  defstruct [:id, :project]
  @type t :: %__MODULE__{id: String.t(), project: String.t()}
end
