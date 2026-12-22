defmodule Exdock.Runtime.Command.Stack do
  @moduledoc false

  @behaviour Exdock.Runtime.Command.Handler

  alias Exdock.Protocol.StackSpec
  alias Exdock.Runtime.Command.Validation
  alias Exdock.Sensitive
  alias Exdock.Server.Jobs
  alias Exdock.Server.State

  @spec_actions [:deploy_stack, :preview_stack]

  defstruct [:action, :node, :project, :spec]

  @type t :: %__MODULE__{
          action: :deploy_stack | :preview_stack | :remove_stack,
          node: String.t(),
          project: String.t(),
          spec: Sensitive.t() | nil
        }

  @spec deploy(term(), StackSpec.t()) :: t()
  def deploy(node, spec), do: with_spec(:deploy_stack, node, spec)

  @spec preview(term(), StackSpec.t()) :: t()
  def preview(node, spec), do: with_spec(:preview_stack, node, spec)

  @spec remove(term(), String.t()) :: t()
  def remove(node, project), do: %__MODULE__{action: :remove_stack, node: node, project: project}

  @impl true
  def kind(%__MODULE__{action: action}), do: action

  @impl true
  def normalize(%__MODULE__{action: action, spec: %Sensitive{value: spec}} = command) when action in @spec_actions do
    with {:ok, node} <- Validation.runtime_node(command.node) do
      if StackSpec.valid?(spec), do: {:ok, %{command | node: node}}, else: {:error, :invalid_stack}
    end
  end

  def normalize(%__MODULE__{action: :remove_stack, project: project} = command) do
    with {:ok, node} <- Validation.runtime_node(command.node) do
      if StackSpec.valid_project?(project), do: {:ok, %{command | node: node}}, else: {:error, :invalid_stack}
    end
  end

  def normalize(%__MODULE__{}), do: {:error, :invalid_command}

  @impl true
  def execute(%State{}, %__MODULE__{action: :deploy_stack} = command),
    do: {:work, Jobs.Client.Stack.deploy(command.node, command.project, command.spec)}

  def execute(%State{}, %__MODULE__{action: :preview_stack} = command),
    do: {:work, Jobs.Client.Stack.preview(command.node, command.project, command.spec)}

  def execute(%State{}, %__MODULE__{action: :remove_stack} = command),
    do: {:work, Jobs.Client.Stack.remove(command.node, command.project)}

  defp with_spec(action, node, %{"project" => project} = spec),
    do: %__MODULE__{action: action, node: node, project: project, spec: Sensitive.wrap(spec)}
end
