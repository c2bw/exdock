defmodule Exdock.Protocol.Command.StackDeploy do
  @moduledoc "Validated stack deploy command."
  @enforce_keys [:id, :spec]
  defstruct [:id, :spec]
  @type t :: %__MODULE__{id: String.t(), spec: Exdock.Protocol.StackSpec.t()}
end
