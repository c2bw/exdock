defmodule Exdock.GitOps do
  @moduledoc """
  Runs Compose stacks from Git repositories.

  Git decides what runs. Users connect repositories here and can pause a stack,
  retry it, or stop one of its containers, all of which the engine respects.
  """

  alias Exdock.Database.Failure
  alias Exdock.GitOps.{Engine, Git, Managed, Overview, Runtime, Secrets, Source, Stack, Store}

  require Logger

  @type id :: integer()
  @type reply :: Engine.reply()

  @finished_restart_policies [nil, "", "no", "on-failure"]

  ## Reading

  @spec subscribe() :: :ok | {:error, term()}
  def subscribe, do: Exdock.Events.subscribe(:stacks)

  @spec overview() :: Overview.t()
  def overview do
    with {:error, :unavailable} <- Engine.overview(), do: Overview.build()
  end

  @doc "Files of a stack exactly as they are in Git, so secrets are still encrypted."
  @spec files(id()) :: [%{path: String.t(), content: String.t() | nil, size: non_neg_integer(), encrypted?: boolean()}]
  def files(stack_id) do
    for %{"path" => path, "content" => content} <- Store.files(stack_id) || [] do
      %{
        path: path,
        content: if(String.printable?(content), do: content),
        size: byte_size(content),
        encrypted?: Secrets.encrypted?(content)
      }
    end
  end

  @spec history(id()) :: [Exdock.GitOps.Deployment.t()]
  def history(stack_id) do
    case Store.stack(stack_id) do
      nil -> []
      stack -> Store.deployments(stack)
    end
  end

  ## Repositories

  @spec change_source(map()) :: Ecto.Changeset.t()
  def change_source(attrs \\ %{}), do: Source.changeset(%Source{}, attrs)

  @spec connect(map()) :: {:ok, Source.t()} | {:error, Ecto.Changeset.t()}
  def connect(attrs) do
    case save_source(%Source{}, attrs) do
      {:ok, source} ->
        check(source.id)
        {:ok, source}

      {:error, {:database_unavailable, _message}} ->
        changeset = attrs |> change_source() |> Ecto.Changeset.add_error(:url, "could not be saved, see the server log")
        {:error, %{changeset | action: :insert}}

      {:error, changeset} ->
        {:error, changeset}
    end
  end

  @doc """
  Changes the credentials. The address is fixed because it identifies the stacks.

  The stored token is never shown, so an empty one means that it stays. To remove
  it, pass `"remove_token" => "true"`.
  """
  @spec update_credentials(id(), map()) ::
          {:ok, Source.t()} | {:error, Ecto.Changeset.t() | :not_found | Failure.reason()}
  def update_credentials(source_id, attrs) do
    with %Source{} = source <- Store.source(source_id) || {:error, :not_found},
         {:ok, source} <- save_source(source, credentials(attrs)) do
      check(source.id)
      {:ok, source}
    end
  end

  defp credentials(%{"remove_token" => "true"} = attrs), do: attrs |> Map.take(["username"]) |> Map.put("token", nil)

  defp credentials(attrs) do
    if String.trim(attrs["token"] || "") == "", do: Map.take(attrs, ["username"]), else: Map.take(attrs, ["username", "token"])
  end

  # Raising here would put the form with the token into the crash report.
  defp save_source(source, attrs) do
    with {:error, {:database_unavailable, message}} = error <- Failure.guard(fn -> Store.save_source(source, attrs) end) do
      Logger.error("Could not save a Git repository: #{message}")
      error
    end
  end

  @doc "Forgets a repository. Its containers keep running."
  @spec disconnect(id()) :: :ok
  def disconnect(source_id) do
    with %Source{} = source <- Store.source(source_id) do
      Store.delete_source(source)
      Git.forget(source)
    end

    Engine.refresh()
  end

  @spec check(id() | :all) :: :ok | {:error, :unavailable}
  def check(source), do: Engine.check(source)

  ## Stacks

  @spec deploy(id()) :: reply()
  def deploy(stack_id), do: Engine.request(stack_id, :manual)

  @doc "Shows what a deployment would change, or what `take_over/1` would."
  @spec preview(id()) :: reply()
  def preview(stack_id) do
    held =
      case find_overview(stack_id) do
        %{status: :takeover, existing: [_ | _] = containers} -> containers |> stopped_on_purpose() |> Enum.map(& &1.service)
        _managed -> []
      end

    Engine.preview(stack_id, held: held)
  end

  @doc """
  Lets Exdock replace containers that something else created.

  Services that are stopped at this moment stay stopped.
  """
  @spec take_over(id()) :: reply()
  def take_over(stack_id) do
    with %Stack{} = stack <- Store.stack(stack_id) || {:error, :not_found} do
      held = stack |> Store.holds() |> MapSet.new(& &1.container)
      stopped = for container <- stopped_on_purpose(existing(stack_id)), container.name not in held, do: container

      # The engine can deploy as soon as it is asked, so it must know these before.
      Enum.each(stopped, &hold_container(stack, &1))

      with {:error, _reason} = refused <- Engine.request(stack_id, :takeover) do
        Enum.each(stopped, &Store.release_hold(stack.node, &1.name))
        refused
      end
    end
  end

  @spec pause(id(), boolean()) :: :ok
  def pause(stack_id, paused?) when is_boolean(paused?),
    # Resuming is a wish to have the stack right, so earlier failures no longer count.
    do: update(stack_id, paused: paused?, attempts: 0, retry_at: nil)

  @doc "Allows the removal of a stack that disappeared from Git."
  @spec approve_removal(id()) :: :ok
  def approve_removal(stack_id), do: update(stack_id, removal_approved: true, attempts: 0, retry_at: nil)

  @doc "Stops managing a stack that disappeared from Git and leaves its containers running."
  @spec release(id()) :: :ok | {:error, :in_git}
  def release(stack_id) do
    case Store.stack(stack_id) do
      %Stack{gone: true} = stack ->
        Store.delete_stack(stack)
        Store.refresh_managed()
        Engine.refresh()

      nil ->
        :ok

      _in_git ->
        {:error, :in_git}
    end
  end

  ## Container actions

  @doc "Remembers that the user stopped a container, before it is stopped."
  @spec hold(String.t(), String.t()) :: :ok
  def hold(node, name) when is_binary(node) and is_binary(name) do
    if Managed.any?() do
      with %{project: project, service: service} <- find_container(node, name),
           true <- Managed.known?(node, project) do
        Store.hold(node, project, service, name)
        Engine.refresh()
      end
    end

    :ok
  end

  def hold(_node, _name), do: :ok

  @doc """
  Starts a container the user had stopped, on the version Git asks for now.

  Returns `:unmanaged` when an ordinary start is the right thing to do.
  """
  @spec start(String.t(), String.t()) :: :unmanaged | {:ok, Ecto.UUID.t()}
  def start(node, name) when is_binary(node) and is_binary(name) do
    with true <- Managed.any?(),
         %{project: project} <- Store.release_hold(node, name),
         %Stack{paused: false, id: id} <- Store.stack_for(node, project),
         {:ok, operation_id} <- Engine.request(id, :start) do
      {:ok, operation_id}
    else
      _ordinary -> :unmanaged
    end
  end

  def start(_node, _name), do: :unmanaged

  @doc "Recreates the containers that belong to Git stacks and returns the others."
  @spec recreate([{String.t(), String.t()}], boolean()) :: {[reply()], [{String.t(), String.t()}]}
  def recreate(containers, pull?) do
    if Managed.any?() do
      {managed, others} =
        containers
        |> Enum.map(&{&1, managed_stack(&1)})
        |> Enum.split_with(fn {_reference, managed} -> managed != nil end)

      replies =
        managed
        |> Enum.group_by(fn {_reference, {stack_id, _service}} -> stack_id end, fn {_, {_, service}} -> service end)
        |> Enum.map(fn {stack_id, services} ->
          Engine.request(stack_id, :recreate, recreate: services, pull: if(pull?, do: services, else: []))
        end)

      {replies, Enum.map(others, &elem(&1, 0))}
    else
      {[], containers}
    end
  end

  defp managed_stack({node, name}) when is_binary(node) and is_binary(name) do
    with %{project: project, service: service} <- find_container(node, name),
         true <- Managed.deployed?(node, project),
         %Stack{id: id} <- Store.stack_for(node, project) do
      {id, service}
    else
      _unmanaged -> nil
    end
  end

  defp managed_stack(_invalid), do: nil

  defp find_container(node, name), do: node |> Runtime.containers() |> Enum.find(&(&1.name == name))

  defp existing(stack_id) do
    case find_overview(stack_id) do
      %{existing: [_ | _] = containers} -> containers
      _none -> []
    end
  end

  defp find_overview(stack_id), do: Enum.find(overview().stacks, &(&1.id == stack_id))

  defp stopped_on_purpose(containers), do: Enum.filter(containers, &stopped_on_purpose?/1)

  # One-shot services are expected to be stopped.
  defp stopped_on_purpose?(%{running?: false, restart: restart}), do: restart not in @finished_restart_policies
  defp stopped_on_purpose?(_container), do: false

  defp hold_container(stack, container), do: Store.hold(stack.node, stack.project, container.service, container.name)

  defp update(stack_id, changes) do
    with %Stack{} = stack <- Store.stack(stack_id), do: Store.update_stack(stack, changes)
    Engine.refresh()
  end
end
