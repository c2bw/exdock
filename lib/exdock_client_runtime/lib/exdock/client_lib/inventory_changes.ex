defmodule Exdock.ClientLib.InventoryChanges do
  @moduledoc """
  Inspects only the containers and images that changed on this node.

  Docker names the containers that changed. For images it does not: a pull also
  takes the tag away from the previous image without an event for it. Changed
  images are therefore found by comparing two listings, which is one cheap request.
  """

  alias Exdock.ClientLib.Container.Inventory
  alias Exdock.ClientLib.{Image, Utils}
  alias Exdock.Docker
  alias Exdock.Docker.Error
  alias Exdock.Protocol.Snapshot

  # A full refresh costs about the same as this many single inspections.
  @max_changes 25

  @type index :: %{String.t() => {[String.t()], [String.t()]} | :unlisted}
  @type changes :: %{
          containers: [Snapshot.Container.t()],
          images: [Snapshot.Image.t()],
          removed_containers: [String.t()],
          removed_images: [String.t()]
        }

  @doc """
  Returns the changes since `index` and the new index.

  Without an index there is nothing to compare with, so only the new index is
  returned. `:resync` means that the server needs a full refresh instead.
  """
  @spec fetch(Docker.Engine.connection(), [String.t()], index() | nil, boolean()) ::
          {:ok, changes() | :resync | nil, index()} | {:error, Error.t()}
  def fetch(conn, container_ids, index, retrieve_resources) do
    with {:ok, containers} <- list(:container_list, Docker.Local.Container.list(conn)),
         {:ok, images} <- list(:image_list, Docker.Local.Image.list(conn)) do
      new_index = index(containers, images)

      if index == nil do
        {:ok, nil, new_index}
      else
        plan = plan(container_ids, containers, images, index, new_index)
        {:ok, inspect_changes(plan, conn, retrieve_resources), new_index}
      end
    end
  end

  defp list(_operation, {:ok, values}), do: {:ok, values}
  defp list(operation, {:error, error}), do: {:error, Utils.docker_error(operation, error)}

  @doc false
  @spec index([map()], [map()]) :: index()
  def index(containers, images) do
    listed = Map.new(images, &{&1."Id", {Enum.sort(&1."RepoTags" || []), Enum.sort(&1."RepoDigests" || [])}})
    unlisted = for %{ImageID: "sha256:" <> _ = id} <- containers, into: %{}, do: {id, :unlisted}
    Map.merge(unlisted, listed)
  end

  @doc false
  @spec plan([String.t()], [map()], [map()], index(), index()) :: map()
  def plan(container_ids, containers, images, index, new_index) do
    wanted = MapSet.new(container_ids)
    changed = Enum.filter(containers, &(&1."Id" in wanted))
    present = MapSet.new(changed, & &1."Id")

    # The server needs the image of every container it receives.
    image_ids =
      for {id, value} <- new_index, Map.get(index, id) != value, into: MapSet.new(changed, & &1."ImageID"), do: id

    tags = Map.new(containers, &{&1."ImageID", &1."Image"})

    %{
      containers: changed,
      images: Enum.filter(images, &(&1."Id" in image_ids)),
      unlisted: for(id <- image_ids, new_index[id] == :unlisted, do: Image.unlisted(id, tags[id])),
      removed_containers: wanted |> MapSet.difference(present) |> Enum.sort(),
      removed_images: index |> Map.keys() |> Enum.reject(&is_map_key(new_index, &1)) |> Enum.sort()
    }
  end

  defp inspect_changes(plan, conn, retrieve_resources) do
    if length(plan.containers) + length(plan.images) > @max_changes do
      :resync
    else
      containers = plan.containers |> Utils.async_stream(&Inventory.fetch_container(conn, &1, retrieve_resources)) |> results()
      images = plan.images |> Utils.async_stream(&Image.fetch(conn, &1)) |> results()

      # A full refresh already knows how to keep what it could not inspect.
      if containers == :error or images == :error do
        :resync
      else
        %{
          containers: containers,
          images: images ++ plan.unlisted,
          removed_containers: plan.removed_containers,
          removed_images: plan.removed_images
        }
      end
    end
  end

  defp results(stream) do
    Enum.reduce(stream, [], fn
      _result, :error -> :error
      {:ok, {:ok, snapshot}}, acc -> [snapshot | acc]
      # Removed since the listing. Its own event follows.
      {:ok, {:error, %Error{status: 404}, _subject}}, acc -> acc
      {:ok, {:error, _error, _subject}}, _acc -> :error
    end)
  end
end
