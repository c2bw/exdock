defmodule Exdock.ClientLib.Jobs.Node do
  @moduledoc """
  Executes node-wide Docker refresh jobs.
  """

  require Logger
  alias Exdock.ClientLib.Utils
  alias Exdock.ClientLib.Jobs.Context
  alias Exdock.Docker.Error
  alias Exdock.Protocol.ImageReference
  alias Exdock.Protocol.Snapshot

  @spec node_refresh(String.t(), keyword(), Context.t()) ::
          {:ok, {map(), map()}} | {:error, Error.t(), {map(), map()}}
  def node_refresh(_job_id, opts, %Context{} = context) do
    Logger.info("Refreshing Node -> fetching [Containers]")
    {engine, conn} = Context.connect(context)
    retrieve_resources = Keyword.get(opts, :retrieve_resources, false)

    with {:ok, containers} <-
           engine.list_containers(conn, retrieve_resources, status: :all),
         :ok <- log_container_result(containers),
         {:ok, images} <- fetch_images(engine, conn) do
      Logger.info("OK | Refreshed [containers, images]")
      {:ok, {containers, add_unlisted_images(images, containers.ok)}}
    else
      {:error, error} -> {:error, error, {%{ok: [], errored: []}, %{ok: [], errored: []}}}
    end
  end

  # Docker's containerd image store stops listing an image once its tag moves to
  # a newer build, even while containers still run on it. Without its image such
  # a container would look deleted to the server.
  defp add_unlisted_images(images, containers) do
    listed = MapSet.new(images.ok, & &1.id)

    unlisted =
      for %{image_id: "sha256:" <> _ = id, image_tag: tag} <- Enum.uniq_by(containers, & &1.image_id),
          not MapSet.member?(listed, id),
          do: unlisted_image(id, tag)

    %{images | ok: images.ok ++ unlisted}
  end

  defp unlisted_image(id, tag) do
    name = image_name(id, tag)

    %Snapshot.Image{
      id: id,
      name: name,
      tags: [],
      # That store identifies images by their digest.
      digest: id,
      repo_digests: [],
      size: 0,
      shared_size: 0,
      build_date: DateTime.from_unix!(0)
    }
  end

  defp image_name(id, tag) when tag in [nil, ""], do: id

  defp image_name(id, tag) do
    if ImageReference.image_id?(tag), do: id, else: ImageReference.repository(tag)
  end

  defp log_container_result(containers) do
    Enum.each(containers.errored, fn {error, container} ->
      Logger.error("Fetch Container [#{container.name}]: #{Utils.error_message(error)}")
    end)

    Logger.info("Fetched Containers [#{length(containers.ok)} successful,#{length(containers.errored)} errored]")

    :ok
  end

  defp fetch_images(engine, conn) do
    Logger.info("Refreshing Node -> fetching [Images]")

    case engine.list_images(conn) do
      {:ok, images} ->
        Enum.each(images.errored, fn {error, id} ->
          Logger.error("Fetch Image [#{inspect(id)}]: #{Utils.error_message(error)}")
        end)

        Logger.info("Fetched Images [#{length(images.ok)} successful,#{length(images.errored)} errored]")

        {:ok, images}

      {:error, error} ->
        {:error, error}
    end
  end
end
