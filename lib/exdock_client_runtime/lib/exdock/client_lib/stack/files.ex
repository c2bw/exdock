defmodule Exdock.ClientLib.Stack.Files do
  @moduledoc """
  Keeps one stack folder in step with the files the server read from Git.

  A manifest outside the stack folder records which files came from Git. Only
  those are ever replaced or deleted, so data a container writes next to its
  Compose file survives every deployment and removal. When Git adds a file where
  such data already exists, the deployment is refused.

  While files change, the previous ones are kept in an undo folder next to the
  manifest instead of in memory, because a stack can be large.
  """

  alias Exdock.Protocol.StackSpec

  @internal_dir ".exdock"

  @type undo :: [{String.t(), {:restore, String.t()} | :delete}]
  @type sync :: %{directory: String.t(), files: %{String.t() => String.t()}, undo: undo(), previous: map()}

  @spec directory(String.t(), String.t()) :: String.t()
  def directory(root, project), do: Path.join(root, project)

  @doc "Path of the Compose override Exdock generates for a stack."
  @spec override_path(String.t(), String.t()) :: String.t()
  def override_path(root, project), do: Path.join([root, @internal_dir, project <> ".override.json"])

  @doc """
  Checks that the stacks folder can be used.

  Inside a container the folder must be mounted from the host. Without the
  mount, files would exist only in the agent and Docker would silently create
  empty folders for them on the host.
  """
  @spec prepare(String.t(), keyword()) :: :ok | {:error, String.t()}
  def prepare(root, opts \\ []) do
    in_container? = Keyword.get_lazy(opts, :in_container?, fn -> File.exists?("/.dockerenv") end)
    mounts = Keyword.get_lazy(opts, :mounts, &mount_points/0)

    cond do
      Path.type(root) != :absolute ->
        {:error, "STACKS_DIR must be an absolute path"}

      in_container? and Path.expand(root) not in mounts ->
        {:error, "The stacks folder is not mounted. Add the volume #{root}:#{root} to the Exdock agent on this node"}

      true ->
        # Stack files can hold decrypted secrets. Closing the top folder keeps
        # other users of the host out, while the files themselves stay readable
        # for whatever user runs inside a container that mounts them.
        with :ok <- File.mkdir_p(Path.join(root, @internal_dir)),
             :ok <- File.chmod(root, 0o700) do
          :ok
        else
          {:error, reason} -> {:error, "The agent cannot write to #{root}: #{:file.format_error(reason)}"}
        end
    end
  end

  @doc "Returns whether Exdock deployed this stack before."
  @spec known?(String.t(), String.t()) :: boolean()
  def known?(root, project), do: read_manifest(root, project) != %{}

  @doc "Writes the desired files, returning what is needed to undo the change."
  @spec sync(String.t(), String.t(), [StackSpec.file()]) :: {:ok, sync()} | {:error, String.t()}
  def sync(root, project, files) do
    directory = directory(root, project)
    previous = read_manifest(root, project)
    desired = Map.new(files, &{&1["path"], digest(&1)})

    # This comes before the manifest is written. Otherwise the next attempt would
    # take a local file for one that came from Git.
    with :ok <- check_local_files(directory, previous, files),
         do: replace_files(root, project, directory, previous, desired, files)
  rescue
    error in File.Error -> {:error, Exception.message(error)}
  end

  defp replace_files(root, project, directory, previous, desired, files) do
    obsolete = previous |> Map.keys() |> Enum.reject(&Map.has_key?(desired, &1)) |> Enum.sort()

    # Recording the union first means an interrupted write can still be cleaned
    # up by the next deployment.
    write_manifest!(root, project, Map.merge(previous, desired))
    make_directory!(directory)
    # An interrupted deployment can have left its undo folder behind.
    File.rm_rf!(undo_path(root, project))
    File.mkdir!(undo_path(root, project))

    changes = Enum.map(obsolete, &{:delete, &1}) ++ Enum.map(files, &{:write, &1})

    case apply_changes(directory, undo_path(root, project), changes) do
      {:ok, undo} -> {:ok, %{directory: directory, files: desired, undo: undo, previous: previous}}
      {:error, reason, undo} -> undo_failed_sync(root, project, directory, undo, previous, reason)
    end
  end

  defp check_local_files(directory, previous, files) do
    files
    |> Enum.reject(&Map.has_key?(previous, &1["path"]))
    |> Enum.find(&local_file?(directory, &1))
    |> case do
      nil ->
        :ok

      %{"path" => path} ->
        {:error,
         describe(path, "a file that did not come from Git already exists there. Move it away on this node, then deploy again")}
    end
  end

  # An identical file loses nothing when Git takes it over. Everything that is not
  # a regular file is handled when the change is applied, and so are unusable
  # parents: one of them can be a file that this sync deletes first.
  defp local_file?(directory, %{"path" => path, "content" => content} = file) do
    target = Path.join(directory, path)

    with :ok <- check_parents(directory, path),
         {:ok, %File.Stat{type: :regular} = stat} <- File.lstat(target) do
      # Comparing the size first avoids reading a large database into memory.
      stat.size != byte_size(content) or rem(stat.mode, 0o1000) != mode(file) or File.read(target) != {:ok, content}
    else
      _nothing_to_protect -> false
    end
  end

  @doc "Keeps the synced files and records them as the ones owned by Git."
  @spec commit(String.t(), String.t(), sync()) :: :ok
  def commit(root, project, %{files: files}) do
    write_manifest!(root, project, files)
    discard_undo(root, project)
  end

  @doc "Restores the folder to its state before `sync/3`."
  @spec rollback(String.t(), String.t(), sync()) :: :ok
  def rollback(root, project, %{directory: directory, undo: undo, previous: previous}) do
    restore(directory, undo)
    discard_undo(root, project)

    if previous == %{} do
      File.rm(manifest_path(root, project))
      File.rm(override_path(root, project))
      File.rmdir(directory)
      :ok
    else
      write_manifest!(root, project, previous)
    end
  end

  @doc "Deletes the files that came from Git and leaves everything else."
  @spec remove(String.t(), String.t()) :: :ok | {:error, String.t()}
  def remove(root, project) do
    directory = directory(root, project)
    paths = root |> read_manifest(project) |> Map.keys() |> Enum.sort()

    case delete_all(directory, paths) do
      :ok ->
        File.rm(manifest_path(root, project))
        File.rm(override_path(root, project))
        File.rmdir(directory)
        :ok

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp delete_all(directory, paths) do
    Enum.reduce_while(paths, :ok, fn path, :ok ->
      case delete(directory, path, &File.rm/1) do
        {:error, reason} -> {:halt, {:error, reason}}
        _deleted_or_unchanged -> {:cont, :ok}
      end
    end)
  end

  defp undo_failed_sync(root, project, directory, undo, previous, reason) do
    rollback(root, project, %{directory: directory, files: %{}, undo: undo, previous: previous})
    {:error, reason}
  end

  defp apply_changes(directory, undo_folder, changes) do
    Enum.reduce_while(changes, {:ok, []}, fn change, {:ok, undo} ->
      backup = Path.join(undo_folder, Integer.to_string(System.unique_integer([:positive])))

      case apply_change(directory, backup, change) do
        :unchanged -> {:cont, {:ok, undo}}
        {:ok, step} -> {:cont, {:ok, [step | undo]}}
        {:error, reason} -> {:halt, {:error, reason, undo}}
      end
    end)
  end

  defp apply_change(directory, backup, {:delete, path}) do
    with :ok <- delete(directory, path, &move(&1, backup)), do: {:ok, {path, {:restore, backup}}}
  end

  defp apply_change(directory, backup, {:write, %{"path" => path, "content" => content} = file}) do
    target = Path.join(directory, path)
    mode = mode(file)

    with :ok <- check_parents(directory, path),
         {:ok, step} <- current(target, path, content, mode, backup),
         :ok <- make_parents(directory, path),
         :ok <- write(target, content, mode) do
      {:ok, step}
    else
      :unchanged -> :unchanged
      {:error, reason} -> {:error, describe(path, reason)}
    end
  end

  defp delete(directory, path, remove) do
    target = Path.join(directory, path)

    with :ok <- check_parents(directory, path),
         {:ok, %File.Stat{type: type}} when type != :directory <- File.lstat(target),
         :ok <- remove.(target) do
      remove_empty_parents(directory, path)
      :ok
    else
      {:error, reason} when reason in [:enoent, :enotdir] -> :unchanged
      {:ok, %File.Stat{type: :directory}} -> :unchanged
      {:error, reason} -> {:error, describe(path, reason)}
    end
  end

  defp current(target, path, content, mode, backup) do
    case File.lstat(target) do
      {:ok, %File.Stat{type: :regular, mode: current_mode}} ->
        case File.read(target) do
          {:ok, ^content} when rem(current_mode, 0o1000) == mode -> :unchanged
          {:ok, _previous} -> with(:ok <- keep(target, backup), do: {:ok, {path, {:restore, backup}}})
          {:error, reason} -> {:error, reason}
        end

      # Docker creates an empty folder when a mounted file was missing.
      {:ok, %File.Stat{type: :directory}} ->
        case File.rmdir(target) do
          :ok -> {:ok, {path, :delete}}
          {:error, _reason} -> {:error, "a folder with content already exists there"}
        end

      {:ok, %File.Stat{}} ->
        {:error, "it is a link or a special file on this node"}

      {:error, :enoent} ->
        {:ok, {path, :delete}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  # A second name for the old file costs nothing, and the file never disappears from
  # its place while it is replaced. Some file systems cannot do this.
  defp keep(target, backup) do
    with {:error, _reason} <- File.ln(target, backup), do: File.cp(target, backup)
  end

  # A folder inside the stack can be a mount of its own, where renaming fails.
  defp move(source, target) do
    with {:error, :exdev} <- File.rename(source, target) do
      temporary = temporary(target)

      with :ok <- File.cp(source, temporary),
           :ok <- File.rename(temporary, target) do
        File.rm(source)
      else
        {:error, reason} ->
          File.rm(temporary)
          {:error, reason}
      end
    end
  end

  defp temporary(target), do: "#{target}.exdock-#{System.unique_integer([:positive])}"

  # Renaming keeps readers from ever seeing half a file. Containers that mount
  # the file keep the old one until they are recreated.
  defp write(target, content, mode) do
    temporary = temporary(target)

    result =
      with {:ok, device} <- File.open(temporary, [:write, :binary, :exclusive]) do
        try do
          with :ok <- File.chmod(temporary, mode), do: IO.binwrite(device, content)
        after
          File.close(device)
        end
      end

    with :ok <- result, :ok <- File.rename(temporary, target) do
      :ok
    else
      {:error, reason} ->
        File.rm(temporary)
        {:error, reason}
    end
  end

  # A container can write to a mounted folder. Refusing links keeps it from
  # redirecting the agent to files elsewhere on the host.
  defp check_parents(directory, path) do
    path
    |> parents()
    |> Enum.reduce_while(:ok, fn parent, :ok ->
      case File.lstat(Path.join(directory, parent)) do
        {:ok, %File.Stat{type: :directory}} -> {:cont, :ok}
        {:ok, %File.Stat{}} -> {:halt, {:error, "#{parent} is not a folder on this node"}}
        {:error, :enoent} -> {:halt, :ok}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  defp make_parents(directory, path) do
    path
    |> parents()
    |> Enum.reduce_while(:ok, fn parent, :ok ->
      case make_directory(Path.join(directory, parent)) do
        :ok -> {:cont, :ok}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  defp make_directory!(directory) do
    with {:error, reason} <- make_directory(directory),
         do: raise(File.Error, reason: reason, action: "create folder", path: directory)
  end

  defp make_directory(directory) do
    case File.mkdir(directory) do
      :ok -> File.chmod(directory, 0o755)
      {:error, :eexist} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  defp remove_empty_parents(directory, path) do
    path |> parents() |> Enum.reverse() |> Enum.each(&File.rmdir(Path.join(directory, &1)))
  end

  defp parents(path) do
    path |> String.split("/") |> Enum.drop(-1) |> Enum.scan(&Path.join(&2, &1))
  end

  defp restore(directory, undo) do
    Enum.each(undo, fn
      {path, :delete} ->
        File.rm(Path.join(directory, path))
        remove_empty_parents(directory, path)

      {path, {:restore, backup}} ->
        make_parents(directory, path)
        move(backup, Path.join(directory, path))
    end)
  end

  defp mode(%{"executable" => true}), do: 0o755
  defp mode(_file), do: 0o644

  defp digest(%{"content" => content} = file),
    do: :sha256 |> :crypto.hash([content, Integer.to_string(mode(file))]) |> Base.encode16(case: :lower)

  defp manifest_path(root, project), do: Path.join([root, @internal_dir, project <> ".json"])

  defp undo_path(root, project), do: Path.join([root, @internal_dir, project <> ".undo"])

  defp discard_undo(root, project) do
    File.rm_rf(undo_path(root, project))
    :ok
  end

  defp read_manifest(root, project) do
    with {:ok, json} <- File.read(manifest_path(root, project)),
         {:ok, %{"files" => %{} = files}} <- JSON.decode(json) do
      Map.filter(files, fn {path, _digest} -> StackSpec.safe_path?(path) end)
    else
      _missing_or_invalid -> %{}
    end
  end

  defp write_manifest!(root, project, files) do
    path = manifest_path(root, project)
    temporary = path <> ".new"
    File.write!(temporary, JSON.encode!(%{"files" => files}))
    File.rename!(temporary, path)
  end

  defp mount_points do
    case File.read("/proc/self/mountinfo") do
      {:ok, content} -> content |> String.split("\n", trim: true) |> Enum.map(&(&1 |> String.split(" ") |> Enum.at(4)))
      {:error, _reason} -> []
    end
  end

  defp describe(path, reason) when is_atom(reason), do: "Cannot update #{path}: #{:file.format_error(reason)}"
  defp describe(path, reason), do: "Cannot update #{path}: #{reason}"
end
