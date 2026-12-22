defmodule Exdock.DockerCliFake do
  @moduledoc "Records docker commands for the calling test and answers from its process dictionary."

  @behaviour Exdock.ClientLib.Stack.Cli

  def answer(key, result), do: Process.put({__MODULE__, key}, result)

  def commands, do: {__MODULE__, :commands} |> Process.get([]) |> Enum.reverse()

  @impl true
  def run(args, _opts) do
    Process.put({__MODULE__, :commands}, [args | Process.get({__MODULE__, :commands}, [])])
    Process.get({__MODULE__, kind(args)}, default(kind(args)))
  end

  defp kind(["ps" | _]), do: :ps
  defp kind(["container", "inspect" | _]), do: :inspect

  defp kind(args) do
    cond do
      "--quiet" in args and "config" in args -> :validate
      "config" in args -> :config
      "--dry-run" in args -> :dry_run
      "pull" in args -> :pull
      "up" in args -> :up
      "down" in args -> :down
    end
  end

  defp default(:config), do: {:ok, ~s({"services":{"app":{},"db":{}}})}
  defp default(:inspect), do: {:ok, "[]"}
  defp default(_kind), do: {:ok, ""}
end
