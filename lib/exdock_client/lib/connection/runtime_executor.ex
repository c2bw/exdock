defmodule Exdock.Client.Connection.RuntimeExecutor do
  @moduledoc """
  Execution boundary for commands handled by the dynamically installed runtime.

  This adapter lets the connection handler route commands without a hard-coded
  reference to the runtime module, which the server installs later.
  """

  @compile {:no_warn_undefined, Exdock.AgentRuntime}

  @callback execute(term()) :: term()

  @spec execute(term()) :: term()
  def execute(command), do: Exdock.AgentRuntime.execute(command)
end
