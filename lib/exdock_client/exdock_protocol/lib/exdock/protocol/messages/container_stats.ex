defmodule Exdock.Protocol.Messages.ContainerStats do
  @moduledoc "One round of periodic statistics from a node."

  @enforce_keys [:node, :samples]
  defstruct [:node, :samples]

  @typedoc "`sample` holds the parts of a Docker stats response that Exdock uses."
  @type sample :: %{id: String.t(), name: String.t(), sample: map()}
  @type t :: %__MODULE__{node: String.t(), samples: [sample()]}
end
