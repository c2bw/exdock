defmodule Exdock.GitRepo do
  @moduledoc "Creates throwaway repositories, so tests read Git the way production does."

  def create!(directory) do
    File.mkdir_p!(directory)
    git!(directory, ["init", "--quiet", "--initial-branch", "main"])
    directory
  end

  @doc "Replaces the whole content with `files` and commits it."
  def commit!(directory, files, message \\ "change") do
    for entry <- File.ls!(directory), entry != ".git", do: File.rm_rf!(Path.join(directory, entry))

    for {path, content} <- files do
      target = Path.join(directory, path)
      File.mkdir_p!(Path.dirname(target))

      case content do
        {:link, to} -> File.ln_s!(to, target)
        {:executable, content} -> write_executable!(target, content)
        content -> File.write!(target, content)
      end
    end

    git!(directory, ["add", "--all"])
    git!(directory, ["commit", "--quiet", "--allow-empty", "-m", message])
    directory |> git!(["rev-parse", "HEAD"]) |> String.trim()
  end

  defp write_executable!(target, content) do
    File.write!(target, content)
    File.chmod!(target, 0o755)
  end

  def git!(directory, args) do
    identity = ["-c", "user.name=Test", "-c", "user.email=test@example.com", "-c", "commit.gpgsign=false"]
    env = [{"GIT_CONFIG_GLOBAL", "/dev/null"}, {"GIT_CONFIG_NOSYSTEM", "1"}]
    {output, 0} = System.cmd("git", identity ++ args, cd: directory, env: env, stderr_to_stdout: true)
    output
  end
end
