defmodule Exdock.Runtime.Mutation.Payload.ForgetNode do
  @moduledoc "Names an offline node that Exdock no longer has to show."

  @enforce_keys [:node]
  defstruct [:node]

  @type t :: %__MODULE__{node: String.t()}
end
