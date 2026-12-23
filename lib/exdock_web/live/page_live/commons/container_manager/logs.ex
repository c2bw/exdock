defmodule ExdockWeb.Commons.ContainerManager.Logs do
  @moduledoc "Logs tab: the container output as of the last fetch."

  use ExdockWeb, :html

  alias Exdock.Container.LogLines
  alias Exdock.Datetime
  alias ExdockWeb.Commons.ContainerManager.LogFormatter

  attr :id, :string, required: true
  attr :logs, :any, default: nil
  attr :form, :any, required: true

  def render(assigns) do
    ~H"""
    <section id={@id} class="flex h-full flex-col gap-3" aria-label="Container logs">
      <div class="flex flex-wrap items-center justify-between gap-3">
        <p class="text-xs tabular-nums text-low-visibility">
          <%= if @logs && @logs.time do %>
            Fetched {@logs.time |> Datetime.utc_to_timezone() |> Datetime.prettify()}
          <% else %>
            Logs are read from the node when you fetch them.
          <% end %>
        </p>
        <.form for={@form} id={@id <> "-form"} phx-submit="container-logs" class="flex items-center gap-2">
          <.input type="hidden" field={@form[:node]} id={@id <> "-node"} />
          <.input type="hidden" field={@form[:container_name]} id={@id <> "-container"} />
          <label for={@id <> "-lines"} class="text-xs text-low-visibility">Newest lines</label>
          <%!-- Keyed by the container only: neither a live update nor fetched logs reset the number. --%>
          <.keep_draft id={@id <> "-lines-field"} saved={{@form[:node].value, @form[:container_name].value}}>
            <.input
              type="number"
              field={@form[:lines]}
              id={@id <> "-lines"}
              min="1"
              max={LogLines.max()}
              step="1"
              required
              autocomplete="off"
              custom_classes="mt-0! h-7 w-24 px-2 py-0 text-xs! tabular-nums text-high-visibility"
            />
          </.keep_draft>
          <button id={@id <> "-fetch"} type="submit" class="quiet-button">
            <.icon name="hero-arrow-path" class="size-3.5" /> {if(@logs, do: "Fetch again", else: "Fetch logs")}
          </button>
        </.form>
      </div>

      <div class="modal-card min-h-40 flex-1 overflow-auto p-3">
        <ul :if={@logs} class="space-y-0.5 text-xs text-mid-visibility">
          <li :for={line <- @logs.lines}>
            <pre class="text-start leading-5">{LogFormatter.format(line)}</pre>
          </li>
        </ul>
        <p :if={is_nil(@logs)} class="py-10 text-center text-xs text-low-visibility">No logs fetched yet.</p>
      </div>
    </section>
    """
  end
end
