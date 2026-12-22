defmodule Exdock.Protocol.Command.StackPreview do
  @moduledoc "Validated stack preview command."
  @enforce_keys [:id, :spec]
  defstruct [:id, :spec]
  @type t :: %__MODULE__{id: String.t(), spec: Exdock.Protocol.StackSpec.t()}
end
