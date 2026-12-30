defmodule Exdock.ClientLib.CommandRunner do
  @moduledoc """
  Owns supervised command execution and command-task correlation.

  The client GenServer remains responsible for publishing protocol results.
  This module starts workers, normalizes executor failures, and resolves worker
  messages back to the command metadata needed by that transport boundary.
  """

  require Logger
  alias Exdock.ClientLib.Execution
  alias Exdock.ClientLib.CommandLock
  alias Exdock.ClientLib.CrashRedaction
  alias Exdock.ClientLib.SealedCommand
  alias Exdock.ClientLib.Jobs.Context

  @task_supervisor Exdock.Client.Connection.TaskSupervisor

  @type task_info :: %{
          required(:id) => String.t(),
          required(:kind) => String.t(),
          required(:pid) => pid(),
          optional(:command) => SealedCommand.t(),
          optional(:mutation_target) => String.t() | nil
        }
  @type tasks :: %{optional(reference()) => task_info()}
  @type outcome :: %{id: String.t(), kind: String.t(), data: term(), error: term(), mutation_target: String.t() | nil}

  @doc """
  Starts a worker for a command.

  The worker receives the command with its permission to run, see `take_command/2`.
  A task keeps everything it was started with until it ends, which would hold the
  files of a stack in memory for as long as Docker Compose runs.
  """
  @spec start(tasks(), SealedCommand.t(), module(), term()) :: tasks()
  def start(tasks, %SealedCommand{id: id, kind: kind} = command, executor, execution_context)
      when is_map(tasks) and is_atom(executor) do
    owner = self()
    target = mutation_target(command.payload)

    task =
      Task.Supervisor.async_nolink(
        @task_supervisor,
        fn -> execute_owned(owner, target, executor, execution_context) end
      )

    Map.put(tasks, task.ref, %{id: id, kind: kind, pid: task.pid, mutation_target: target, command: command})
  end

  @doc "Hands the command of a worker over, so that only the worker still holds it."
  @spec take_command(tasks(), pid()) :: {:ok, SealedCommand.t(), tasks()} | :error
  def take_command(tasks, worker) when is_map(tasks) and is_pid(worker) do
    case Enum.find(tasks, fn {_ref, task} -> task.pid == worker end) do
      {ref, %{command: command} = task} -> {:ok, command, Map.put(tasks, ref, Map.delete(task, :command))}
      _unknown_or_taken -> :error
    end
  end

  defp execute_owned(owner, target, executor, execution_context) do
    key = {:command_worker, self()}
    {:ok, _} = Registry.register(Exdock.AgentRegistry, key, nil)

    try do
      # Registration precedes admission. If the dispatcher died before tracking
      # this worker, it cannot enter replaceable runtime code or touch Docker.
      case GenServer.call(owner, :authorize_command, :infinity) do
        {:ok, %SealedCommand{payload: command}} ->
          CommandLock.run(target, fn -> execute_safely(command, executor, execution_context) end)

        {:error, reason} ->
          {nil, reason}
      end
    catch
      :exit, _reason -> {nil, :command_owner_unavailable}
    after
      Registry.unregister(Exdock.AgentRegistry, key)
    end
  end

  @doc "Container mutations use the stable container name; stack operations use the Compose project."
  @spec mutation_target(map()) :: String.t() | nil
  def mutation_target(%{"kind" => kind, "args" => [target | _]})
      when kind in ["container_start", "container_stop", "container_restart", "container_recreate"] and is_binary(target),
      do: String.trim_leading(target, "/")

  # Compose operations on one project must never overlap, even across a server
  # restart that forgot about the first one.
  def mutation_target(%{"kind" => kind, "args" => [%{"project" => project}]})
      when kind in ["stack_deploy", "stack_preview"] and is_binary(project),
      do: "stack:" <> project

  def mutation_target(%{"kind" => "stack_remove", "args" => [project]}) when is_binary(project),
    do: "stack:" <> project

  def mutation_target(_command), do: nil

  @spec complete(tasks(), reference(), {term(), term()}) ::
          {:ok, tasks(), outcome()} | :unknown
  def complete(tasks, ref, {data, error}) when is_map(tasks) and is_reference(ref) do
    case Map.pop(tasks, ref) do
      {%{id: id, kind: kind} = task, remaining_tasks} ->
        Process.demonitor(ref, [:flush])

        {:ok, remaining_tasks, %{id: id, kind: kind, data: data, error: error, mutation_target: Map.get(task, :mutation_target)}}

      {nil, _remaining_tasks} ->
        :unknown
    end
  end

  @spec worker_down(tasks(), reference(), pid(), term()) ::
          {:ok, tasks(), outcome()} | :unknown
  def worker_down(tasks, ref, pid, reason)
      when is_map(tasks) and is_reference(ref) and is_pid(pid) do
    case Map.pop(tasks, ref) do
      {%{id: id, kind: kind, pid: ^pid} = task, remaining_tasks} ->
        reason = CrashRedaction.reason(reason)
        Logger.error("Agent command worker exited: #{inspect(reason)}")

        {:ok, remaining_tasks,
         %{
           id: id,
           kind: kind,
           data: nil,
           error: {:command_worker_exit, inspect(reason)},
           mutation_target: Map.get(task, :mutation_target)
         }}

      {_unknown_task, _remaining_tasks} ->
        :unknown
    end
  end

  @spec execute_safely(map(), module(), term()) :: {term(), term()}
  def execute_safely(command, executor, execution_context)
      when is_map(command) and is_atom(executor),
      do: execute_safely(command["kind"], command, executor, execution_context)

  # A failure is described by the kind only. Using the command there would keep it in
  # memory until it is done.
  defp execute_safely(command_kind, command, executor, execution_context) do
    result =
      case execution_context do
        %Context{} = context ->
          command
          |> Execution.wrap(context)
          |> executor.execute()

        _other ->
          executor.execute(command)
      end

    case result do
      {:ok, data} -> {data, nil}
      {:error, error, data} -> {data, error}
    end
  rescue
    exception ->
      message = failure(command_kind, exception, &Exception.message/1)
      stacktrace = __STACKTRACE__ |> CrashRedaction.stacktrace() |> Exception.format_stacktrace()
      Logger.error("Agent command crashed: #{message}\n#{stacktrace}")
      {nil, {:exception, message}}
  catch
    kind, reason ->
      message = failure(command_kind, reason, &inspect/1)
      Logger.error("Agent command exited: (#{kind}) #{message}")
      {nil, {kind, message}}
  end

  # The message is logged and sent to the server, and could quote the files of a stack.
  defp failure(kind, reason, _describe) when kind in ["stack_deploy", "stack_preview"],
    do: "#{inspect(CrashRedaction.kind(reason))} (details are left out, as they can contain secrets)"

  defp failure(_kind, reason, describe), do: describe.(reason)
end
