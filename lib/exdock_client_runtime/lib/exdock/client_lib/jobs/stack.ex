defmodule Exdock.ClientLib.Jobs.Stack do
  @moduledoc """
  Deploys, previews, and removes Compose stacks with the real Docker Compose.
  """

  require Logger

  alias Exdock.ClientLib, as: Client
  alias Exdock.ClientLib.Jobs.Context
  alias Exdock.ClientLib.Memory
  alias Exdock.ClientLib.Stack.{Containers, Files, Project}
  alias Exdock.Protocol.StackSpec

  @output_lines 200
  @update_bytes 8_000
  @protected_message "This stack contains Exdock itself, which cannot be deployed or removed from Exdock"
  @nothing_to_start "Every service in this stack is stopped by the user"

  @type result :: {:ok, map()} | {:error, String.t(), map()}

  @spec stack_deploy(String.t(), StackSpec.t(), Context.t()) :: result()
  def stack_deploy(job_id, %{"project" => project, "files" => files} = spec, %Context{} = context) do
    Logger.info("Deploying stack [#{project}]")
    spec = without_contents(spec)
    %{docker_cli: cli, stacks_dir: root} = context

    outcome =
      with :ok <- Files.prepare(root),
           {:ok, before} <- unprotected_containers(cli, project),
           :ok <- check_ownership(spec, before, root),
           {:ok, sync} <- Files.sync(root, project, files),
           :ok <- Memory.release(),
           {:ok, config} <- load_or_rollback(context, spec, sync) do
        Files.commit(root, project, sync)
        up(job_id, spec, config, before, context)
      end

    finish(outcome, "Deploy", spec)
  end

  @doc """
  Reports what a first deployment would change.

  Compose resolves mounts and environment files relative to the real stack
  folder, so the files are put in place for the dry run and then taken back.
  """
  @spec stack_preview(String.t(), StackSpec.t(), Context.t()) :: result()
  def stack_preview(_job_id, %{"project" => project, "files" => files} = spec, %Context{} = context) do
    spec = without_contents(spec)
    %{docker_cli: cli, stacks_dir: root} = context

    outcome =
      with :ok <- Files.prepare(root),
           {:ok, containers} <- unprotected_containers(cli, project),
           {:ok, sync} <- Files.sync(root, project, files) do
        try do
          Memory.release()
          with {:ok, config} <- load(context, spec, sync), do: preview(spec, config, containers, context)
        after
          Files.rollback(root, project, sync)
        end
      end

    finish(outcome, "Preview", spec)
  end

  @spec stack_remove(String.t(), String.t(), Context.t()) :: result()
  def stack_remove(job_id, project, %Context{docker_cli: cli, stacks_dir: root}) do
    Logger.info("Removing stack [#{project}]")

    outcome =
      with :ok <- Files.prepare(root),
           {:ok, _containers} <- unprotected_containers(cli, project),
           # Volumes are kept on purpose: a commit must not be able to erase data.
           {:ok, output} <-
             cli.run(["compose", "--ansi", "never", "--progress", "plain", "-p", project, "down", "--remove-orphans"],
               cd: root,
               on_output: publisher(job_id, :stack_remove, [])
             ),
           :ok <- Files.remove(root, project) do
        {:ok, %{"project" => project, "output" => tail(output), "containers" => []}}
      end

    finish(outcome, "Remove", %{"project" => project, "redact" => []})
  end

  # Everything after writing the files needs only their paths. Compose can run for
  # many minutes, so the contents must not stay in memory until it is done.
  defp without_contents(%{"files" => files} = spec), do: %{spec | "files" => Enum.map(files, &Map.delete(&1, "content"))}

  defp up(job_id, %{"project" => project, "held" => held} = spec, config, before, context) do
    services = Project.services(config) -- held

    {status, output} = start_services(job_id, spec, services, context)
    {:ok, current} = list_or(context.docker_cli, project, before)

    data = %{
      "project" => project,
      "output" => tail(output),
      "services" => Project.services(config),
      "containers" => Containers.to_wire(current),
      "previous" => Containers.to_wire(before)
    }

    if status == :ok, do: {:ok, data}, else: {:error, reason(output), data}
  end

  # Without service names, Compose would act on the whole project.
  defp start_services(_job_id, _spec, [], _context), do: {:ok, @nothing_to_start}

  defp start_services(job_id, spec, services, %Context{docker_cli: cli} = context) do
    opts = [on_output: publisher(job_id, :stack_deploy, spec["redact"])]
    compose = compose_arguments(context, spec, true)
    # A service can be gone from the newest version of the files.
    pull = Enum.filter(services, &(&1 in spec["pull"]))
    recreate = Enum.filter(services, &(&1 in spec["recreate"]))

    commands =
      if(pull == [], do: [], else: [compose ++ ["pull", "--ignore-buildable" | pull]]) ++
        [up_arguments(context, spec, services)] ++
        if(recreate == [],
          do: [],
          else: [compose ++ ["up", "--detach", "--no-build", "--no-deps", "--force-recreate" | recreate]]
        )

    Enum.reduce_while(commands, {:ok, ""}, fn command, {:ok, previous} ->
      case cli.run(command, opts) do
        {:ok, output} -> {:cont, {:ok, join_output(previous, output)}}
        {:error, output} -> {:halt, {:error, join_output(previous, output)}}
      end
    end)
  end

  defp join_output("", output), do: output
  defp join_output(previous, output), do: previous <> "\n" <> output

  defp preview(%{"held" => held} = spec, config, containers, context) do
    services = Project.services(config) -- held

    with {:ok, output} <- dry_run(spec, services, context) do
      {:ok,
       %{
         "project" => spec["project"],
         "output" => tail(output),
         "services" => Project.services(config),
         "containers" => Containers.to_wire(containers),
         "storage" => storage_changes(config, containers)
       }}
    end
  end

  defp dry_run(_spec, [], _context), do: {:ok, @nothing_to_start}

  defp dry_run(spec, services, %Context{docker_cli: cli} = context),
    do: cli.run(up_arguments(context, spec, services) ++ ["--dry-run"], [])

  # Mounts that change are the way a takeover can appear to lose data.
  defp storage_changes(config, containers) do
    desired = Project.mounts(config)

    for %{"service" => service, "mounts" => current} <- containers,
        wanted = desired[service],
        {target, source} <- current,
        wanted[target] != source do
      %{"service" => service, "target" => target, "from" => source, "to" => wanted[target]}
    end
  end

  defp up_arguments(context, spec, services) do
    compose_arguments(context, spec, true) ++
      ["up", "--detach", "--no-build", "--remove-orphans", "--quiet-pull"] ++
      held_arguments(spec) ++ services
  end

  # Without this, Compose starts a stopped service when another depends on it.
  defp held_arguments(%{"held" => []}), do: []
  defp held_arguments(_spec), do: ["--no-deps"]

  defp load_or_rollback(%Context{stacks_dir: root} = context, %{"project" => project} = spec, sync) do
    case load(context, spec, sync) do
      {:ok, config} ->
        {:ok, config}

      {:error, reason} ->
        Files.rollback(root, project, sync)
        {:error, reason}
    end
  end

  defp load(%Context{docker_cli: cli, stacks_dir: root} = context, %{"project" => project} = spec, sync) do
    arguments = compose_arguments(context, spec, false)

    with {:ok, _output} <- cli.run(arguments ++ ["config", "--quiet"], []),
         {:ok, json} <- cli.run(arguments ++ ["config", "--format", "json"], stdout_only: true),
         {:ok, config} <- decode(json),
         :ok <- check_not_protected(Project.protected?(config)) do
      root
      |> Files.override_path(project)
      |> File.write!(JSON.encode!(Project.override(config, sync.directory, sync.files)))

      {:ok, config}
    end
  end

  defp compose_arguments(%Context{stacks_dir: root}, %{"project" => project, "files" => files}, override?) do
    directory = Files.directory(root, project)
    paths = MapSet.new(files, & &1["path"])

    compose_files =
      [StackSpec.compose_files(), StackSpec.override_files()]
      |> Enum.map(fn names -> Enum.find(names, &MapSet.member?(paths, &1)) end)
      |> Enum.reject(&is_nil/1)
      |> Enum.map(&Path.join(directory, &1))

    generated = if override?, do: [Files.override_path(root, project)], else: []

    ["compose", "--ansi", "never", "--progress", "plain", "--project-directory", directory, "-p", project] ++
      Enum.flat_map(compose_files ++ generated, &["-f", &1])
  end

  defp decode(json) do
    case JSON.decode(json) do
      {:ok, %{} = config} -> {:ok, config}
      _invalid -> {:error, "Docker Compose returned an unreadable configuration"}
    end
  end

  defp unprotected_containers(cli, project) do
    with {:ok, containers} <- Containers.list(cli, project),
         :ok <- check_not_protected(Containers.protected?(containers)) do
      {:ok, containers}
    end
  end

  # The manifest exists as soon as Exdock deployed the stack once.
  defp check_ownership(%{"adopt" => false, "project" => project}, [_ | _] = containers, root) do
    if Files.known?(root, project),
      do: :ok,
      else: {:error, StackSpec.foreign_containers(), %{"project" => project, "containers" => Containers.to_wire(containers)}}
  end

  defp check_ownership(_spec, _containers, _root), do: :ok

  defp check_not_protected(true), do: {:error, @protected_message}
  defp check_not_protected(false), do: :ok

  defp list_or(cli, project, fallback) do
    with {:error, _reason} <- Containers.list(cli, project), do: {:ok, fallback}
  end

  defp publisher(job_id, name, secrets) do
    fn lines ->
      message = lines |> Enum.join("\n") |> redact(secrets) |> String.slice(0, @update_bytes)
      Client.send_job_update_message(job_id, name, message)
    end
  end

  defp finish({:ok, data}, action, %{"project" => project, "redact" => secrets}) do
    Logger.info("OK | #{action} stack [#{project}]")
    {:ok, redact_output(data, secrets)}
  end

  defp finish({:error, reason}, action, %{"project" => project} = spec),
    do: finish({:error, reason, %{"project" => project}}, action, spec)

  defp finish({:error, reason, data}, action, %{"project" => project, "redact" => secrets}) do
    Logger.error("#{action} stack [#{project}] failed")
    # It can have failed before the files were written.
    Memory.release()
    {:error, redact(reason, secrets), redact_output(data, secrets)}
  end

  defp redact_output(%{"output" => output} = data, secrets), do: %{data | "output" => redact(output, secrets)}
  defp redact_output(data, _secrets), do: data

  defp redact(text, []), do: text
  defp redact(text, secrets), do: String.replace(text, secrets, "[hidden]")

  defp tail(output), do: output |> String.split("\n") |> Enum.take(-@output_lines) |> Enum.join("\n")

  defp reason(output), do: output |> String.split("\n", trim: true) |> Enum.take(-5) |> Enum.join("\n")
end
