defmodule Exdock.Server.Jobs.Client.Stack do
  @moduledoc "Builds remote jobs that run Docker Compose on a node."

  alias Exdock.Sensitive
  alias Exdock.Server.Jobs.{Detail, Spec}
  alias Exdock.Server.Jobs.Payload.StackAction

  @spec deploy(String.t(), String.t(), Sensitive.t()) :: Detail.t()
  def deploy(node, project, %Sensitive{} = spec), do: detail(:stack_deploy, node, project, spec)

  @spec preview(String.t(), String.t(), Sensitive.t()) :: Detail.t()
  def preview(node, project, %Sensitive{} = spec), do: detail(:stack_preview, node, project, spec)

  @spec remove(String.t(), String.t()) :: Detail.t()
  def remove(node, project), do: detail(:stack_remove, node, project, project)

  defp detail(name, node, project, parameter),
    do: Detail.new(name, Spec.new(Spec.Remote.new(node), [parameter], StackAction.new(node, project)))
end
