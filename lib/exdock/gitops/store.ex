defmodule Exdock.GitOps.Store do
  @moduledoc "Database access for Git sources and their stacks."

  import Ecto.Query

  alias Exdock.GitOps.{Deployment, Hold, Managed, Source, Stack}
  alias Exdock.Database.UserSettings
  alias Exdock.Repo
  alias Exdock.Settings.UserFieldCatalog

  @doc "Whether Exdock may change nodes because of what Git contains."
  @spec enabled?() :: boolean()
  def enabled? do
    user = UserFieldCatalog.default_user()
    # Nothing is stored until the first setting is changed.
    Repo.one(from s in UserSettings, where: s.user == ^user, select: s.gitops_enabled) != false
  end

  @spec sources() :: [Source.t()]
  def sources, do: Repo.all(from s in Source, order_by: [s.url, s.branch])

  @spec source(integer()) :: Source.t() | nil
  def source(id), do: Repo.get(Source, id)

  @spec save_source(Source.t(), map()) :: {:ok, Source.t()} | {:error, Ecto.Changeset.t()}
  def save_source(source, attrs), do: source |> Source.changeset(attrs) |> Repo.insert_or_update()

  @spec delete_source(Source.t()) :: :ok
  def delete_source(%Source{id: id}) do
    {:ok, _result} =
      Repo.transaction(fn ->
        Enum.each(Repo.all(from s in Stack, where: s.source_id == ^id), &delete_stack/1)
        Repo.delete_all(from s in Source, where: s.id == ^id)
      end)

    refresh_managed()
  end

  @spec record_source_error(Source.t(), String.t()) :: Source.t() | nil
  def record_source_error(%Source{id: id}, reason) do
    # The source can be disconnected while it is being read.
    with %Source{} = source <- source(id),
         do: source |> Ecto.Changeset.change(last_error: reason, checked_at: now()) |> Repo.update!()
  end

  @spec stacks() :: [Stack.t()]
  def stacks, do: Repo.all(from s in Stack, order_by: [s.node, s.project], preload: :source)

  @spec stack(integer()) :: Stack.t() | nil
  def stack(id), do: Stack |> Repo.get(id) |> Repo.preload(:source)

  @spec files(integer()) :: Exdock.GitOps.FileList.t() | nil
  def files(stack_id), do: Repo.one(from s in Stack, where: s.id == ^stack_id, select: s.files)

  @spec trees(Source.t()) :: %{{String.t(), String.t()} => String.t()}
  def trees(%Source{id: id}) do
    from(s in Stack, where: s.source_id == ^id, select: {{s.node, s.project}, s.tree}) |> Repo.all() |> Map.new()
  end

  @spec update_stack(Stack.t(), keyword()) :: Stack.t()
  def update_stack(%Stack{} = stack, changes), do: stack |> Ecto.Changeset.change(changes) |> Repo.update!()

  @doc "Forgets a stack without touching its containers."
  @spec delete_stack(Stack.t()) :: :ok
  def delete_stack(%Stack{id: id, node: node, project: project}) do
    Repo.delete_all(from h in Hold, where: h.node == ^node and h.project == ^project)
    Repo.delete_all(from s in Stack, where: s.id == ^id)
    :ok
  end

  @spec holds() :: [Hold.t()]
  def holds, do: Repo.all(from h in Hold, order_by: h.container)

  @spec holds(Stack.t()) :: [Hold.t()]
  def holds(%Stack{node: node, project: project}),
    do: Repo.all(from h in Hold, where: h.node == ^node and h.project == ^project, order_by: h.container)

  @spec hold(String.t(), String.t(), String.t(), String.t()) :: :ok
  def hold(node, project, service, container) do
    Repo.insert!(%Hold{node: node, project: project, service: service, container: container},
      on_conflict: {:replace, [:project, :service]},
      conflict_target: [:node, :container]
    )

    :ok
  end

  @doc "Removes a hold and returns it, or `nil` when the user had not stopped the container."
  @spec release_hold(String.t(), String.t()) :: Hold.t() | nil
  def release_hold(node, container) do
    with %Hold{} = hold <- Repo.get_by(Hold, node: node, container: container) do
      Repo.delete_all(from h in Hold, where: h.id == ^hold.id)
      hold
    end
  end

  @doc "Drops holds for services that no longer exist in the stack."
  @spec prune_holds(Stack.t(), [String.t()]) :: :ok
  def prune_holds(%Stack{node: node, project: project}, services) do
    Repo.delete_all(from h in Hold, where: h.node == ^node and h.project == ^project and h.service not in ^services)
    :ok
  end

  @spec stack_for(String.t(), String.t()) :: Stack.t() | nil
  def stack_for(node, project), do: Repo.get_by(Stack, node: node, project: project)

  @deployments_kept 30

  @spec record_deployment(Stack.t(), map()) :: Deployment.t()
  def record_deployment(%Stack{node: node, project: project}, attrs) do
    deployment = Repo.insert!(struct!(%Deployment{node: node, project: project}, attrs))

    kept =
      from d in Deployment,
        where: d.node == ^node and d.project == ^project,
        order_by: [desc: d.id],
        limit: @deployments_kept,
        select: d.id

    Repo.delete_all(from d in Deployment, where: d.node == ^node and d.project == ^project and d.id not in subquery(kept))

    deployment
  end

  @spec deployments(Stack.t()) :: [Deployment.t()]
  def deployments(%Stack{node: node, project: project}),
    do: Repo.all(from d in Deployment, where: d.node == ^node and d.project == ^project, order_by: [desc: d.id])

  @doc """
  Publishes which stacks belong to Git for the rest of the server.

  While GitOps is off, their containers are treated like any others.
  """
  @spec refresh_managed() :: :ok
  def refresh_managed do
    enabled? = enabled?()

    from(s in Stack, select: {{s.node, s.project}, not is_nil(s.deployed_tree)})
    |> Repo.all()
    |> Map.new(fn {stack, deployed?} -> {stack, enabled? and deployed?} end)
    |> Managed.put()
  end

  @doc "Stores everything read from one commit as a single unit."
  @spec apply_checkout(Source.t(), map(), [map()], [map()]) :: {:ok, Source.t()} | {:error, String.t()}
  def apply_checkout(%Source{id: id}, checkout, found, rejected) do
    result = Repo.transaction(fn -> store_checkout(id, checkout, found, rejected) end)
    refresh_managed()
    result
  end

  defp store_checkout(id, checkout, found, rejected) do
    source = source(id) || Repo.rollback("The repository was disconnected")
    existing = Map.new(Repo.all(from s in Stack, select: s), &{{&1.node, &1.project}, &1})

    conflicts = Enum.flat_map(found, &store_found(&1, existing[{&1.node, &1.project}], source, checkout))
    present = MapSet.new(found ++ rejected, &{&1.node, &1.project})

    for {key, %Stack{source_id: ^id} = stack} <- existing, key not in present, do: stack_missing(stack)
    protect_emptied_nodes(source)

    problems = Enum.map(rejected, &"#{&1.node}/#{&1.project}: #{&1.reason}") ++ conflicts

    source
    |> Ecto.Changeset.change(
      commit: checkout.commit,
      commit_title: checkout.title,
      problems: problems,
      last_error: nil,
      checked_at: now()
    )
    |> Repo.update!()
  end

  defp store_found(found, nil, source, checkout) do
    Repo.insert!(%Stack{
      source_id: source.id,
      node: found.node,
      project: found.project,
      path: found.path,
      tree: found.tree,
      commit: checkout.commit,
      files: found.files
    })

    []
  end

  defp store_found(found, %Stack{source_id: source_id} = stack, %Source{id: source_id}, checkout) do
    # New files deserve fresh attempts, whatever went wrong with the old ones.
    changes =
      if found.files == :unchanged,
        do: [],
        else: [files: found.files, tree: found.tree, attempts: 0, retry_at: nil, last_error: nil]

    update_stack(
      stack,
      [path: found.path, commit: checkout.commit, gone: false, removal_approved: true] ++ changes
    )

    []
  end

  defp store_found(found, %Stack{}, _source, _checkout),
    do: ["#{found.node}/#{found.project}: another repository already defines this stack"]

  # Exdock never touched the node for this stack, so there is nothing to remove.
  defp stack_missing(%Stack{deployed_tree: nil, adopted: false} = stack), do: delete_stack(stack)

  defp stack_missing(%Stack{gone: false} = stack),
    do: update_stack(stack, gone: true, attempts: 0, retry_at: nil, last_error: nil)

  defp stack_missing(%Stack{} = stack), do: stack

  # Emptying a whole node is more often a mistake, such as a renamed folder,
  # than a wish. The user has to confirm it.
  defp protect_emptied_nodes(%Source{id: id, commit: previous_commit}) do
    kept = Repo.all(from s in Stack, where: not s.gone, distinct: true, select: s.node)

    from(s in Stack, where: s.source_id == ^id and s.gone and s.commit == ^(previous_commit || "") and s.node not in ^kept)
    |> Repo.update_all(set: [removal_approved: false])
  end

  defp now, do: DateTime.utc_now(:second)
end
