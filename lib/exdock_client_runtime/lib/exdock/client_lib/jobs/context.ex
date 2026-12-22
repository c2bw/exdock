defmodule Exdock.ClientLib.Jobs.Context do
  @moduledoc false

  alias Exdock.Docker.Engine

  @default_stacks_dir "/opt/exdock/stacks"

  @enforce_keys [:engine]
  defstruct [:engine, docker_cli: Exdock.ClientLib.Stack.Cli, stacks_dir: @default_stacks_dir]

  @type t :: %__MODULE__{engine: module(), docker_cli: module(), stacks_dir: String.t()}

  @spec new(module()) :: t()
  def new(engine) when is_atom(engine), do: %__MODULE__{engine: engine}

  @spec runtime() :: t()
  def runtime do
    %{new(Engine.adapter()) | stacks_dir: Application.get_env(:exdock_client, :stacks_dir, @default_stacks_dir)}
  end

  @spec connect(t()) :: {module(), term()}
  def connect(%__MODULE__{engine: engine}) do
    {engine, engine.connect()}
  end
end
