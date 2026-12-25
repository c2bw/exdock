defmodule Exdock.ReadModel do
  @moduledoc """
  Explicit read-only projections of Exdock's authoritative runtime state.

  Named queries replace executable callbacks. Page projections are assembled in
  one call so every returned value comes from the same runtime revision.
  """

  alias Exdock.NodeId
  alias Exdock.Runtime.Coordinator
  alias Exdock.Metrics.History
  alias Exdock.ReadModel.{PageSnapshot, Repository, RepositoryOverview}

  @type projection :: :nodes | :containers | :images | :repositories | :cluster_info

  @spec page([projection()]) :: Exdock.ReadModel.Page.t()
  def page(projections) when is_list(projections) do
    projections
    |> PageSnapshot.build()
    |> then(&struct!(Exdock.ReadModel.Page, &1))
  end

  @doc "Returns a page shell and node detail captured from one runtime revision."
  @spec node_page(String.t(), [projection()]) ::
          {Exdock.ReadModel.Page.t(), Exdock.ReadModel.Node.t() | :not_found}
  def node_page(node_id, projections) when is_binary(node_id) and is_list(projections) do
    case NodeId.validate(node_id) do
      :ok ->
        {page, node_detail} = PageSnapshot.build_node(node_id, projections)
        {struct!(Exdock.ReadModel.Page, page), node_detail}

      {:error, _reason} ->
        {page(projections), :not_found}
    end
  end

  @doc "Git repositories and the stacks found in them."
  @spec stacks() :: Exdock.GitOps.Overview.t()
  defdelegate stacks(), to: Exdock.GitOps, as: :overview

  @spec stack_files(integer()) :: [map()]
  defdelegate stack_files(id), to: Exdock.GitOps, as: :files

  @spec stack_history(integer()) :: [Exdock.GitOps.Deployment.t()]
  defdelegate stack_history(id), to: Exdock.GitOps, as: :history

  @doc "Timeframes that `container_metrics/3` accepts, shortest first."
  @spec metrics_timeframes() :: [History.timeframe()]
  defdelegate metrics_timeframes(), to: History, as: :timeframes

  @doc "Stored metrics of a container up to now."
  @spec container_metrics(String.t(), String.t(), String.t()) :: {:ok, History.t()} | {:error, term()}
  def container_metrics(node, container, timeframe_id) do
    case History.timeframe(timeframe_id) do
      {:ok, timeframe} -> History.fetch(node, container, timeframe)
      :error -> {:error, :unknown_timeframe}
    end
  end

  @doc "Says whether a node sends metrics: `:off` in the settings, or not supported by its agent."
  @spec metrics_collection(String.t()) :: :on | :off | :unsupported | :disconnected
  def metrics_collection(node) do
    page = Coordinator.query({:page, [:nodes]})

    case page.nodes[node] do
      _node when not page.user_settings.container_metrics -> :off
      %{metadata: %{"container_stats" => true}} -> :on
      %{metadata: %{"container_stats" => false}} -> :unsupported
      _offline -> :disconnected
    end
  end

  @spec repository_data([Repository.t()], String.t()) :: Repository.t()
  def repository_data(repositories, repository_url)
      when is_list(repositories) and is_binary(repository_url) do
    Enum.find(repositories, &(&1.url == repository_url)) ||
      Repository.default(repository_url)
  end

  @spec repository_overview([Repository.t()], map(), map()) :: RepositoryOverview.t()
  def repository_overview(repositories, containers, images) when is_list(repositories),
    do: RepositoryOverview.from_repositories(repositories, containers, images)
end
