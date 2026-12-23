defmodule Exdock.Server.Jobs.Payload.StackAction do
  @moduledoc "Metadata shared by stack deploy, preview, and remove jobs."

  @enforce_keys [:node, :project]
  defstruct [:node, :project]

  @type t :: %__MODULE__{node: String.t(), project: String.t()}

  @spec new(String.t(), String.t()) :: t()
  def new(node, project) when is_binary(node) and is_binary(project),
    do: %__MODULE__{node: node, project: project}
end
