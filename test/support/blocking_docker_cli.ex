defmodule Exdock.BlockingDockerCli do
  @moduledoc "Reports to the test when Compose starts the services, and waits for it."

  @behaviour Exdock.ClientLib.Stack.Cli

  @impl true
  def run(args, _opts) do
    cond do
      "json" in args ->
        {:ok, ~s({"services":{"app":{}}})}

      "up" in args ->
        send(Application.fetch_env!(:exdock, __MODULE__), {:compose_up, self()})

        receive do
          :continue -> {:ok, ""}
        end

      true ->
        {:ok, ""}
    end
  end
end
