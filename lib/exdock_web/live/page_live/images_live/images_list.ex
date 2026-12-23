defmodule ExdockWeb.ImagesLive.ImagesList do
  use ExdockWeb, :html
  alias Exdock.Size

  attr :id, :string, required: true
  attr :nodename, :any, required: true
  attr :images, :any, required: true

  def render(assigns) do
    ~H"""
    <div id={@id} class="modal-card overflow-x-auto">
      <table class="card-table m-0 w-full table-auto text-left">
        <thead class="border-b border-primary text-xs font-semibold text-low-visibility">
          <tr>
            <th class="px-3 py-2">Tags</th>
            <th class="px-3 py-2">Usage</th>
            <th class="px-3 py-2">Built</th>
            <th class="px-3 py-2 text-right">Size</th>
            <th class="px-3 py-2 text-right">Reclaimable</th>
            <th class="px-3 py-2">Image ID</th>
            <th class="px-3 py-2 text-right">Actions</th>
          </tr>
        </thead>

        <tbody id={"#{@id}-stream"} phx-update="stream" class="divide-y divide-primary">
          <%= for {id, row} <- @images do %>
            <.image_row id={id} image={row.image} nodename={@nodename} />
          <% end %>
        </tbody>
      </table>
    </div>
    """
  end

  defp image_row(assigns) do
    assigns =
      assign(assigns,
        tags: image_tags(assigns.image),
        in_use?: image_in_use?(assigns.image),
        locked?: image_delete_lock?(assigns.image)
      )

    ~H"""
    <tr id={@id} class="images-list-row text-xs text-high-visibility transition-colors">
      <td data-wide class="max-w-72 px-3 py-1.5">
        <span class="block truncate font-mono font-semibold" title={@tags}>{@tags}</span>
      </td>

      <td class="px-3 py-1.5">
        <span class={[
          "inline-flex whitespace-nowrap rounded-full px-2 py-0.5 font-semibold",
          if(@in_use?, do: "bg-emerald-500/10 text-container-updated", else: "bg-amber-500/10 text-warning")
        ]}>
          {if(@in_use?, do: "In use", else: "Unused")}
        </span>
      </td>

      <td data-label="Built" class="whitespace-nowrap px-3 py-1.5 tabular-nums text-mid-visibility">
        <time datetime={DateTime.to_iso8601(@image.build_date)}>{format_build_date(@image.build_date)}</time>
      </td>
      <td data-label="Size" class="whitespace-nowrap px-3 py-1.5 text-right font-semibold tabular-nums">
        {@image.size_human}
      </td>
      <td data-label="Reclaimable" class="whitespace-nowrap px-3 py-1.5 text-right tabular-nums text-mid-visibility">
        {if(@in_use?, do: "-", else: reclaimable_space(@image.size, @image.shared_size))}
      </td>
      <td class="max-w-40 px-3 py-1.5">
        <span class="block truncate font-mono text-low-visibility" title={@image.id}>{@image.id}</span>
      </td>

      <td data-end class="px-3 py-1.5">
        <div class="flex items-center justify-end gap-1.5">
          <.confirm_delete
            :if={not @in_use?}
            id={"#{@id}-delete"}
            event="image_delete"
            description={if(@locked?, do: "Image #{@tags} is locked and cannot be deleted", else: "Delete image #{@tags}")}
            disabled={@locked?}
            phx-value-nodename={@nodename}
            phx-value-imageid={@image.id}
            phx-value-imagetags={@image.tags}
          />
          <button
            id={"#{@id}-lock"}
            type="button"
            phx-click="image_delete_lock"
            phx-value-nodename={@nodename}
            phx-value-imageid={@image.id}
            phx-value-tolock={to_string(not @locked?)}
            class={[
              "image-lock-button inline-grid size-7 shrink-0 place-items-center rounded-md transition-colors",
              if(@locked?, do: "bg-[var(--accent-soft)] text-eye", else: "text-low-visibility")
            ]}
            aria-label={if(@locked?, do: "Allow image #{@tags} to be deleted", else: "Protect image #{@tags} from deletion")}
            title={if(@locked?, do: "Allow deletion", else: "Protect from deletion")}
          >
            <.icon name={if(@locked?, do: "hero-lock-closed", else: "hero-lock-open")} class="size-4" />
          </button>
        </div>
      </td>
    </tr>
    """
  end

  defp image_tags(%{tags: []}), do: "untagged"
  defp image_tags(%{tags: tags}) when is_list(tags), do: Enum.join(tags, ", ")
  defp image_tags(%{tags: tags}) when is_binary(tags), do: tags
  defp image_tags(_image), do: "untagged"

  defp format_build_date(%DateTime{} = datetime), do: Calendar.strftime(datetime, "%Y-%m-%d %H:%M")
  defp format_build_date(datetime), do: to_string(datetime)

  defp reclaimable_space(total, total), do: "-"
  defp reclaimable_space(total, shared), do: Size.human_readable(total - shared)

  defp image_delete_lock?(%{delete_lock: lock}) when is_boolean(lock), do: lock
  defp image_delete_lock?(%{settings: %{delete_lock: lock}}) when is_boolean(lock), do: lock
  defp image_delete_lock?(_), do: false

  defp image_in_use?(%{in_use: in_use}) when is_boolean(in_use), do: in_use
  defp image_in_use?(_), do: false
end
