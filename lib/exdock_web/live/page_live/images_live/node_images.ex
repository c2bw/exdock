defmodule ExdockWeb.ImagesLive.NodeImages do
  use ExdockWeb, :live_component
  alias ExdockWeb.PageLive.Utils.IdUtils
  alias Exdock.Size

  @impl true
  def update(%{images: images} = assigns, socket) do
    rows =
      images
      |> Enum.sort(&(&1.tags >= &2.tags))
      |> Enum.map(fn image ->
        %{
          id: IdUtils.create_id("#{assigns.id}-image-#{image.id}"),
          image: image
        }
      end)

    socket =
      socket
      |> assign(Map.drop(assigns, [:images]))
      |> stream(:images, rows, reset: true)

    {:ok, socket}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div id={@id} class="space-y-4">
      <.delete_unused info={@info.images.unused} node={@node} />
      <ExdockWeb.ImagesLive.ImagesList.render
        id={IdUtils.create_id("images_list#{@id}")}
        nodename={@node}
        images={@streams.images}
      />
    </div>
    """
  end

  defp delete_unused(assigns) do
    ~H"""
    <div class="modal-card flex flex-wrap items-center gap-x-3 gap-y-2 px-4 py-3">
      <.icon name="hero-archive-box" class="size-5 shrink-0 text-warning" />
      <p class="min-w-0 flex-1 basis-48 text-sm text-mid-visibility">
        <span class="font-semibold text-high-visibility">
          {@info.images_count} unused {if(@info.images_count == 1, do: "image", else: "images")}
        </span>
        <span :if={@info.images_count > 0} class="whitespace-nowrap tabular-nums">
          using about {Size.human_readable(@info.total_bytesize - @info.shared_bytesize)}
        </span>
      </p>
      <.confirm_delete
        id={IdUtils.create_id("delete-unused-images-#{@node}")}
        event="image_delete_unused"
        label="Delete unused"
        question={"Delete #{@info.images_count}?"}
        description={"Delete #{@info.images_count} unused images from #{@node}"}
        disabled={@info.images_count == 0}
        solid?={true}
        phx-value-node={@node}
      />
    </div>
    """
  end
end
