defmodule Exdock.ClientLib.CrashSecretsTest do
  # The files of a stack are decrypted when the agent gets them, so nothing that
  # goes wrong with them may print them.
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias Exdock.AgentRuntime.Wire
  alias Exdock.ClientLib.{CommandDispatcher, CommandRunner}
  alias Exdock.Protocol.{Message, StackSpec}
  alias Exdock.TestSupport.{BlockingCommandExecutor, FailingStackExecutor}

  @secret "hunter2secret"

  for failure <- ["raise", "function_clause", "exit"] do
    @failure failure
    test "a stack command that fails with #{failure} does not reveal its files" do
      {{data, error}, log} = with_log(fn -> CommandRunner.execute_safely(deploy(@failure), FailingStackExecutor, nil) end)

      assert data == nil
      assert Wire.encode_error(error) != nil
      refute inspect(error) =~ @secret
      assert log =~ "Agent command"
      refute log =~ @secret
    end
  end

  test "other commands still report what went wrong" do
    command = Message.command("container", "container_start", ["app"])
    {{nil, error}, log} = with_log(fn -> CommandRunner.execute_safely(command, FailingStackExecutor, nil) end)

    assert Wire.encode_error(error) == "exception: container is gone"
    assert log =~ "container is gone"
    assert log =~ "failing_stack_executor.ex"
  end

  test "a dispatcher that crashes on a stack does not reveal it" do
    Process.flag(:trap_exit, true)
    # Without its task supervisor, the dispatcher cannot start the command.
    {:ok, dispatcher} = CommandDispatcher.start_link({"node", self(), FailingStackExecutor, Wire, nil}, name: nil)
    log = crash_log(dispatcher, fn -> CommandDispatcher.execute(deploy("job-1"), dispatcher) end)

    assert log =~ "CommandDispatcher"
    assert log =~ "job-1"
    assert log =~ "command_dispatcher.ex"
    refute log =~ @secret
  end

  test "a dispatcher that crashes later does not reveal running and waiting stacks" do
    Process.flag(:trap_exit, true)
    start_supervised!({Task.Supervisor, name: Exdock.Client.Connection.TaskSupervisor})
    {:ok, dispatcher} = CommandDispatcher.start_link({"node", self(), BlockingCommandExecutor, Wire, nil}, name: nil)
    CommandDispatcher.execute(deploy("running"), dispatcher)
    assert_receive {:command_started, "running", _worker}
    CommandDispatcher.execute(deploy("waiting"), dispatcher)

    log = crash_log(dispatcher, fn -> GenServer.cast(dispatcher, :unknown) end)

    assert log =~ "waiting"
    refute log =~ @secret
  end

  defp crash_log(process, crash) do
    capture_log(fn ->
      crash.()
      assert_receive {:EXIT, ^process, _reason}
    end)
  end

  defp deploy(id) do
    files = [StackSpec.file("compose.yaml", "services: {}"), StackSpec.file(".env", "PASSWORD=#{@secret}")]
    command = Message.command(id, "stack_deploy", [StackSpec.new("web", files, redact: [@secret])])
    Map.put(command, "test_owner", self())
  end
end
