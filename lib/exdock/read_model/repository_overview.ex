defmodule Exdock.ReadModel.RepositoryOverview do
  @moduledoc """
  Derived release-overview data consumed by the releases LiveView.
  """

  alias Exdock.ReadModel.{Repository, RepositoryPage, RepositoryUsage}

  @states [:unknown, :ok, :not_found, :rate_limit, :unsupported, :error]

  defstruct entries: [],
            page_counts: %{
              unknown: 0,
              ok: 0,
              not_found: 0,
              rate_limit: 0,
              unsupported: 0,
              error: 0
            },
            total_release_count: 0

  @type t :: %__MODULE__{
          entries: [RepositoryUsage.t()],
          page_counts: %{required(RepositoryPage.state()) => non_neg_integer()},
          total_release_count: non_neg_integer()
        }

  @spec from_repositories([Repository.t()], map(), map()) :: t()
  def from_repositories(repositories, containers \\ %{}, images \\ %{}) when is_list(repositories) do
    %__MODULE__{
      entries: repositories |> RepositoryUsage.build_all(containers, images) |> sort(),
      page_counts: page_counts(repositories),
      total_release_count: Enum.sum(Enum.map(repositories, &length(&1.releases)))
    }
  end

  # Newest version first. Repositories without releases follow by name.
  defp sort(entries) do
    {without_release, with_release} = Enum.split_with(entries, &is_nil(&1.latest))

    Enum.sort_by(with_release, & &1.latest.time_released, {:desc, DateTime}) ++
      Enum.sort_by(without_release, & &1.repository.label)
  end

  defp page_counts(repositories) do
    Enum.reduce(repositories, empty_page_counts(), fn %Repository{page: page}, counts ->
      Map.update!(counts, page_state(page), &(&1 + 1))
    end)
  end

  defp page_state(%RepositoryPage{last_check: nil}), do: :unknown
  defp page_state(%RepositoryPage{state: state}) when state in @states, do: state

  defp empty_page_counts, do: Map.new(@states, &{&1, 0})
end
