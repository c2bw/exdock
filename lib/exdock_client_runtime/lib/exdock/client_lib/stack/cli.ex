defmodule Exdock.ClientLib.Stack.Cli do
  @moduledoc """
  Runs the `docker` command-line client for Compose operations.

  Compose interpolates variables from its process environment. The agent's own
  environment holds the server credentials, so only the few variables Docker
  needs are passed on.
  """

  @passed_environment ~w(PATH HOME DOCKER_HOST DOCKER_CONFIG DOCKER_CERT_PATH DOCKER_TLS_VERIFY TMPDIR)
  @flush_interval_ms 500
  @timeout_ms :timer.minutes(28)

  @type result :: {:ok, String.t()} | {:error, String.t()}

  @callback run([String.t()], keyword()) :: result()

  @doc """
  Runs `docker` with the given arguments.

  Options:

    * `:cd` - working directory
    * `:on_output` - receives new output lines, at most twice per second
    * `:stdout_only` - discards stderr so machine-readable output stays intact
    * `:timeout` - stops the command after this many milliseconds
  """
  @spec run([String.t()], keyword()) :: result()
  def run(args, opts \\ []) when is_list(args) do
    case System.find_executable("docker") do
      nil -> {:error, "The docker command is not installed in the agent"}
      docker -> run_executable(docker, args, opts)
    end
  end

  defp run_executable(docker, args, opts) do
    {executable, args, stderr} = command(docker, args, Keyword.get(opts, :stdout_only, false))

    port =
      Port.open(
        {:spawn_executable, executable},
        [:binary, :exit_status, :hide, args: args, env: environment()] ++
          stderr ++ working_directory(opts[:cd])
      )

    state = %{
      port: port,
      output: [],
      partial: "",
      pending: [],
      on_output: Keyword.get(opts, :on_output, fn _lines -> :ok end),
      flush_at: now(),
      deadline: now() + Keyword.get(opts, :timeout, @timeout_ms)
    }

    collect(state)
  end

  # Ports cannot discard stderr on their own.
  defp command(docker, args, true),
    do: {"/bin/sh", ["-c", "exec \"$@\" 2>/dev/null", "sh", docker | args], []}

  defp command(docker, args, false), do: {docker, args, [:stderr_to_stdout]}

  defp working_directory(nil), do: []
  defp working_directory(directory), do: [cd: directory]

  defp environment do
    for {name, _value} <- System.get_env(), name not in @passed_environment do
      {String.to_charlist(name), false}
    end
  end

  defp collect(%{port: port} = state) do
    receive do
      {^port, {:data, chunk}} ->
        [partial | complete] = (state.partial <> chunk) |> String.split("\n") |> Enum.reverse()

        collect(maybe_flush(%{state | output: [state.output, chunk], partial: partial, pending: complete ++ state.pending}))

      {^port, {:exit_status, status}} ->
        finish(status, state)
    after
      wait(state) -> if now() >= state.deadline, do: stop(state), else: collect(maybe_flush(state))
    end
  end

  defp finish(status, state) do
    flush(if state.partial == "", do: state, else: %{state | pending: [state.partial | state.pending]})
    output = state.output |> IO.iodata_to_binary() |> String.trim_trailing() |> printable()
    if status == 0, do: {:ok, output}, else: {:error, failure(output, status)}
  end

  defp stop(%{port: port} = state) do
    case Port.info(port, :os_pid) do
      {:os_pid, pid} -> System.cmd("kill", ["-TERM", Integer.to_string(pid)], stderr_to_stdout: true)
      nil -> :ok
    end

    close(port)
    flush(state)
    {:error, "The docker command took too long and was stopped"}
  end

  # The command can end by itself, or because of the signal, and take the port with it.
  defp close(port) do
    Port.close(port)
  rescue
    ArgumentError -> true
  end

  defp failure("", status), do: "docker exited with status #{status}"
  defp failure(output, _status), do: output

  defp maybe_flush(state), do: if(now() >= state.flush_at, do: flush(state), else: state)

  defp flush(%{pending: []} = state), do: state

  defp flush(%{pending: pending} = state) do
    pending |> Enum.reverse() |> Enum.map(&printable/1) |> state.on_output.()
    %{state | pending: [], flush_at: now() + @flush_interval_ms}
  end

  defp wait(%{pending: []} = state), do: max(state.deadline - now(), 0)
  defp wait(state), do: max(min(state.flush_at, state.deadline) - now(), 0)

  defp now, do: System.monotonic_time(:millisecond)

  defp printable(text), do: String.replace_invalid(text)
end
