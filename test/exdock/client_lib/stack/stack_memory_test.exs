defmodule Exdock.ClientLib.Stack.StackMemoryTest do
  # Runs under the names that the agent uses.
  use ExUnit.Case, async: false

  alias Exdock.AgentRuntime.{Executor, Wire}
  alias Exdock.BlockingDockerCli
  alias Exdock.ClientLib.CommandDispatcher
  alias Exdock.ClientLib.Jobs.Context
  alias Exdock.Protocol.{Message, StackSpec}

  @moduletag :tmp_dir
  @moduletag :capture_log
  @file_bytes 1_000_000

  test "nothing holds the files of a stack while Docker Compose runs", %{tmp_dir: root} do
    start_supervised!({Task.Supervisor, name: Exdock.Client.Connection.TaskSupervisor})
    Application.put_env(:exdock, BlockingDockerCli, self())
    on_exit(fn -> Application.delete_env(:exdock, BlockingDockerCli) end)

    context = %{Context.new(nil) | docker_cli: BlockingDockerCli, stacks_dir: root}
    dispatcher = start_supervised!({CommandDispatcher, {"node", self(), Executor, Wire, context}})

    for {id, content} <- [{"first", "a"}, {"replaced", "b"}] do
      deploy(dispatcher, id, content)
      assert_receive {:compose_up, worker}, 5_000

      assert held_bytes(worker) < @file_bytes
      assert held_bytes(dispatcher) < @file_bytes
      assert held_bytes(Process.whereis(Exdock.Client.Connection.TaskSupervisor)) < @file_bytes

      send(worker, :continue)
      assert_receive {:"$gen_cast", {:client_message, {:result, %{"id" => ^id, "error" => nil}}}}, 5_000
      assert File.read!(Path.join(root, "web/big.bin")) == String.duplicate(content, @file_bytes)
    end
  end

  # A separate function, so that the test process does not matter.
  defp deploy(dispatcher, id, content) do
    files = [StackSpec.file("compose.yaml", "x"), StackSpec.file("big.bin", String.duplicate(content, @file_bytes))]
    CommandDispatcher.execute(Message.command(id, "stack_deploy", [StackSpec.new("web", files)]), dispatcher)
  end

  defp held_bytes(pid) do
    {:binary, binaries} = Process.info(pid, :binary)
    binaries |> Enum.map(&elem(&1, 1)) |> Enum.sum()
  end
end
