defmodule Exdock.ReadModel.RepositoryUsage do
  @moduledoc """
  Relates one tracked repository to the containers and images that use it.

  The running version is read from the image tag. A tag naming a full version is
  compared with the project's releases. A tag that moves, such as `latest` or
  `17`, only tells which releases are out of its range, so the registry check of
  the image decides whether it is current.
  """

  alias Exdock.ImageReference
  alias Exdock.ReadModel.{Container, Release, ReleaseVersion, Repository}

  @enforce_keys [:repository, :status]
  defstruct [:repository, :status, :latest, containers: [], images: [], releases: [], newer_count: 0]

  @type container_status :: :behind | :current | :unknown
  @type status :: container_status() | :no_releases
  @type container :: %{
          node: String.t(),
          name: String.t(),
          tag: String.t(),
          status: container_status(),
          newer_count: non_neg_integer()
        }
  @type release_row :: %{
          release: Release.t(),
          prerelease?: boolean(),
          latest?: boolean(),
          newer?: boolean(),
          running: [container()]
        }
  @type t :: %__MODULE__{
          repository: Repository.t(),
          status: status(),
          latest: Release.t() | nil,
          containers: [container()],
          images: [String.t()],
          releases: [release_row()],
          newer_count: non_neg_integer()
        }

  @doc "Builds one entry per repository from the per-node container and image lists."
  @spec build_all([Repository.t()], map(), map()) :: [t()]
  def build_all(repositories, containers, images) when is_list(repositories) do
    containers = group_containers(containers)
    images = group_images(images)

    Enum.map(repositories, fn %Repository{url: url} = repository ->
      build(repository, Map.get(containers, url, []), Map.get(images, url, []))
    end)
  end

  defp build(%Repository{releases: releases} = repository, containers, images) do
    project = repository.label |> String.split("/") |> List.last()

    versions =
      releases
      |> Enum.sort_by(& &1.time_released, {:desc, DateTime})
      |> Enum.map(&versioned(&1, project))

    latest = latest(versions)
    containers = Enum.map(containers, &compare_container(&1, project, versions, latest))

    %__MODULE__{
      repository: repository,
      status: status(releases, containers),
      latest: latest && latest.release,
      containers: Enum.map(containers, &Map.delete(&1, :version)),
      images: images,
      releases: Enum.map(versions, &release_row(&1, latest, containers)),
      newer_count: containers |> Enum.map(& &1.newer_count) |> Enum.max(fn -> 0 end)
    }
  end

  defp versioned(release, project) do
    %{
      release: release,
      version: parsed(release.version, project),
      prerelease?: ReleaseVersion.prerelease?(release.version)
    }
  end

  # Patches for older lines are often published after a newer version, so the
  # highest stable version wins over the most recent date.
  defp latest(versions) do
    stable = Enum.reject(versions, & &1.prerelease?)
    candidates = if stable == [], do: versions, else: stable

    case Enum.filter(candidates, & &1.version) do
      [] -> List.first(candidates)
      [first | rest] -> Enum.reduce(rest, first, &highest/2)
    end
  end

  defp highest(candidate, best) do
    if ReleaseVersion.compare(candidate.version, best.version) == :gt, do: candidate, else: best
  end

  defp compare_container(container, project, versions, latest) do
    tag = image_tag(container.core.image_tag)
    version = parsed(tag, project)
    {status, newer_count} = compare(tag, version, versions, latest, container.core.image_status)

    %{
      node: container.node,
      name: container.name,
      tag: tag,
      version: version,
      status: status,
      newer_count: newer_count
    }
  end

  defp compare(_tag, _version, _versions, nil, _image_status), do: {:unknown, 0}

  defp compare(_tag, %ReleaseVersion{} = running, versions, %{version: %ReleaseVersion{} = latest}, image_status) do
    case ReleaseVersion.compare(running, ReleaseVersion.truncate(latest, ReleaseVersion.precision(running))) do
      :lt -> {:behind, Enum.count(versions, &newer?(&1, running))}
      :eq -> if exact?(running, latest), do: {:current, 0}, else: moving_tag(image_status)
      # A higher main number means that the image is numbered differently.
      :gt -> if hd(running.numbers) == hd(latest.numbers), do: {:current, 0}, else: {:unknown, 0}
    end
  end

  # Without comparable numbers a tag can still name a release literally.
  defp compare(tag, _version, versions, latest, image_status) do
    stable = Enum.filter(versions, &(not &1.prerelease? or &1 == latest))

    case Enum.find_index(stable, &(&1.release.version == tag)) do
      nil -> moving_tag(image_status)
      _index when tag == latest.release.version -> {:current, 0}
      index -> {:behind, index}
    end
  end

  defp moving_tag(:updated), do: {:current, 0}
  defp moving_tag(:outdated), do: {:behind, 0}
  defp moving_tag(_status), do: {:unknown, 0}

  defp newer?(%{prerelease?: true}, _running), do: false
  defp newer?(%{version: nil}, _running), do: false
  defp newer?(_release, nil), do: false

  defp newer?(%{version: version}, running),
    do: ReleaseVersion.compare(ReleaseVersion.truncate(version, ReleaseVersion.precision(running)), running) == :gt

  defp exact?(running, release), do: ReleaseVersion.precision(running) >= ReleaseVersion.precision(release)

  defp release_row(%{release: release, version: version} = versioned, latest, containers) do
    %{
      release: release,
      prerelease?: versioned.prerelease?,
      latest?: versioned == latest,
      newer?: Enum.any?(containers, &(&1.status == :behind and newer?(versioned, &1.version))),
      running: containers |> Enum.filter(&runs?(&1, release, version)) |> Enum.map(&Map.delete(&1, :version))
    }
  end

  defp runs?(%{tag: tag}, %Release{version: tag}, _version), do: true
  defp runs?(%{version: nil}, _release, _version), do: false
  defp runs?(_container, _release, nil), do: false

  defp runs?(%{version: running}, _release, version),
    do: exact?(running, version) and ReleaseVersion.compare(running, version) == :eq

  defp status([], _containers), do: :no_releases
  defp status(_releases, []), do: :unknown

  defp status(_releases, containers) do
    cond do
      Enum.any?(containers, &(&1.status == :behind)) -> :behind
      Enum.all?(containers, &(&1.status == :current)) -> :current
      true -> :unknown
    end
  end

  defp group_containers(containers) do
    for {_node, node_containers} <- containers,
        %Container{core: %{is_deleted: false}} = container <- node_containers do
      container
    end
    |> Enum.sort_by(&{&1.name, &1.node})
    |> Enum.group_by(& &1.core.repository_url)
  end

  defp group_images(images) do
    for {_node, node_images} <- images,
        image <- node_images,
        is_binary(image.name) and not ImageReference.image_id?(image.name) do
      {image.metadata.repository_url, ImageReference.truncate_tag(image.name)}
    end
    |> Enum.uniq()
    |> Enum.sort()
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
  end

  defp parsed(text, project) do
    case ReleaseVersion.parse(text, project) do
      {:ok, version} -> version
      :error -> nil
    end
  end

  # `registry:5000/team/app:1.2@sha256:…` is running the tag `1.2`.
  defp image_tag(reference) when is_binary(reference) do
    [name | _digest] = String.split(reference, "@", parts: 2)

    case name |> String.split("/") |> List.last() |> String.split(":", parts: 2) do
      [_name, tag] -> tag
      [_name] -> "latest"
    end
  end

  defp image_tag(_reference), do: "latest"
end
