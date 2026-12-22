defmodule Exdock.GitOps.Git do
  @moduledoc """
  Reads a repository with the `git` command, which works the same for GitHub,
  GitLab, and any other host.

  Only the newest commit is downloaded, into a disposable bare repository.
  Nothing is ever checked out or executed.
  """

  alias Exdock.GitOps.Source

  @ref "refs/exdock/head"
  @timeout_seconds "120"

  @type entry :: %{type: :blob | :tree | :link | :submodule, mode: String.t(), id: String.t(), size: integer(), path: String.t()}
  @type checkout :: %{directory: String.t(), commit: String.t(), title: String.t(), entries: [entry()]}

  @spec fetch(Source.t()) :: {:ok, checkout()} | {:error, String.t()}
  def fetch(%Source{} = source) do
    directory = directory(source)
    refspec = "+refs/heads/#{source.branch}:#{@ref}"

    with :ok <- init(directory),
         {:ok, _output} <-
           git(directory, ["fetch", "--quiet", "--depth", "1", "--no-tags", "--", source.url, refspec], source),
         {:ok, details} <- git(directory, ["log", "-1", "--format=%H%n%s", @ref]),
         {:ok, listing} <- git(directory, ["ls-tree", "-r", "-t", "-z", "-l", @ref]) do
      [commit | title] = String.split(details, "\n", parts: 2)
      title = title |> List.first("") |> String.trim() |> String.replace_invalid()
      {:ok, %{directory: directory, commit: String.trim(commit), title: title, entries: parse_listing(listing)}}
    end
  end

  @spec read_blob(String.t(), String.t()) :: {:ok, binary()} | {:error, String.t()}
  def read_blob(directory, id), do: git(directory, ["cat-file", "blob", id])

  @doc "Deletes the local copy of a repository."
  @spec forget(Source.t()) :: :ok
  def forget(%Source{} = source) do
    File.rm_rf(directory(source))
    :ok
  end

  @doc false
  @spec parse_listing(binary()) :: [entry()]
  def parse_listing(listing) do
    for line <- String.split(listing, "\0", trim: true) do
      [details, path] = String.split(line, "\t", parts: 2)
      [mode, type, id, size] = String.split(details)
      %{type: type(mode, type), mode: mode, id: id, size: size(size), path: path}
    end
  end

  defp type("120000", _type), do: :link
  defp type("160000", _type), do: :submodule
  defp type(_mode, "tree"), do: :tree
  defp type(_mode, "blob"), do: :blob

  defp size("-"), do: 0
  defp size(size), do: String.to_integer(size)

  defp init(directory) do
    with :ok <- File.mkdir_p(directory),
         {:ok, _output} <- git(directory, ["init", "--quiet", "--bare"]) do
      :ok
    else
      {:error, reason} when is_atom(reason) -> {:error, "Cannot create #{directory}: #{:file.format_error(reason)}"}
      {:error, reason} -> {:error, reason}
    end
  end

  defp git(directory, args, source \\ nil) do
    case System.find_executable("git") do
      nil -> {:error, "The git command is not installed on the Exdock server"}
      git -> run(git, directory, args, source)
    end
  end

  defp run(git, directory, args, source) do
    {command, prefix} =
      case System.find_executable("timeout") do
        nil -> {git, []}
        timeout -> {timeout, [@timeout_seconds, git]}
      end

    # Errors go to a file so they never mix with file contents on stdout.
    error_file = Path.join(directory, "exdock-error-#{System.unique_integer([:positive])}")

    try do
      {output, status} =
        System.cmd("/bin/sh", ["-c", "file=$1; shift; exec \"$@\" 2>\"$file\"", "sh", error_file, command | prefix ++ args],
          cd: directory,
          env: environment(directory, source)
        )

      if status == 0, do: {:ok, output}, else: {:error, failure(status, File.read(error_file))}
    after
      File.rm(error_file)
    end
  end

  # The credential is passed through the environment and bound to the repository
  # address, so it shows up in neither the process list nor error messages.
  defp environment(directory, source) do
    [
      {"GIT_DIR", directory},
      {"GIT_TERMINAL_PROMPT", "0"},
      {"GIT_CONFIG_NOSYSTEM", "1"},
      {"GIT_CONFIG_GLOBAL", "/dev/null"},
      {"GIT_ALLOW_PROTOCOL", Enum.join(Source.allowed_schemes(), ":")},
      {"GIT_ASKPASS", "/bin/false"},
      {"LC_ALL", "C"}
    ] ++ credentials(source)
  end

  defp credentials(%Source{token: token, url: url, username: username}) when is_binary(token) and token != "" do
    username = if username in [nil, ""], do: "oauth2", else: username

    [
      {"GIT_CONFIG_COUNT", "1"},
      {"GIT_CONFIG_KEY_0", "http.#{url}.extraHeader"},
      {"GIT_CONFIG_VALUE_0", "Authorization: Basic " <> Base.encode64("#{username}:#{token}")}
    ]
  end

  defp credentials(_source), do: []

  defp failure(124, _error), do: "The repository did not answer in time"

  defp failure(_status, {:ok, error}) when error != "" do
    error = String.replace_invalid(error)

    cond do
      error =~ "couldn't find remote ref" -> "The branch does not exist in this repository"
      error =~ ~r/Authentication failed|could not read (Username|Password)|terminal prompts disabled/ -> authentication_failure()
      error =~ ~r/Repository not found|returned error: 40[134]/ -> authentication_failure()
      true -> error |> String.split("\n", trim: true) |> Enum.take(3) |> Enum.join(" ")
    end
  end

  defp failure(status, _error), do: "git exited with status #{status}"

  defp authentication_failure, do: "The repository was not found, or the token cannot read it"

  defp directory(%Source{id: id}) do
    base = Application.get_env(:exdock, :gitops_cache_dir) || Path.join(System.tmp_dir!(), "exdock-git")
    Path.join(base, to_string(id))
  end
end
