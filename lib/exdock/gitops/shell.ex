defmodule Exdock.GitOps.Shell do
  @moduledoc """
  Runs `git` and `sops` with a time limit and without the server's own secrets
  in their environment.

  Standard output and standard error are kept apart, because the output is often
  file content.
  """

  @timeout_seconds "120"
  # A helper program never needs the database key or the session secret.
  @inherited ~w(PATH HOME TMPDIR SSL_CERT_FILE SSL_CERT_DIR HTTP_PROXY HTTPS_PROXY NO_PROXY http_proxy https_proxy no_proxy)

  @type failure :: {:error, :not_installed | {non_neg_integer(), String.t()}}

  @doc """
  Runs a program in `directory`.

  Exit status `124` means that the time limit was reached.
  """
  @spec run(String.t(), [String.t()], String.t(), [{String.t(), String.t()}]) :: {:ok, binary()} | failure()
  def run(program, args, directory, env) do
    case System.find_executable(program) do
      nil -> {:error, :not_installed}
      path -> execute(limited(path) ++ args, directory, env)
    end
  end

  defp limited(path) do
    case System.find_executable("timeout") do
      nil -> [path]
      timeout -> [timeout, @timeout_seconds, path]
    end
  end

  defp execute(command, directory, env) do
    error_file = Path.join(directory, "exdock-error-#{System.unique_integer([:positive])}")
    script = ["-c", "file=$1; shift; exec \"$@\" 2>\"$file\"", "sh", error_file]

    try do
      case System.cmd("/bin/sh", script ++ command, cd: directory, env: environment(env)) do
        {output, 0} -> {:ok, output}
        {_output, status} -> {:error, {status, read_error(error_file)}}
      end
    after
      File.rm(error_file)
    end
  end

  defp environment(env) do
    dropped = for {name, _value} <- System.get_env(), name not in @inherited, do: {name, nil}
    dropped ++ env
  end

  defp read_error(path) do
    case File.read(path) do
      {:ok, error} -> error |> String.replace_invalid() |> String.trim()
      {:error, _reason} -> ""
    end
  end
end
