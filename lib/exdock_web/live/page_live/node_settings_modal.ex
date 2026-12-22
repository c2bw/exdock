defmodule ExdockWeb.PageLive.NodeSettingsModal do
  @moduledoc "Settings dialog of one node, shared by every page that lists nodes."

  use ExdockWeb, :html

  attr :id, :string, required: true
  attr :modal_id, :string, required: true
  attr :form, :any, required: true
  attr :settings, :any, required: true
  attr :node, :any, required: true

  def render(assigns) do
    ~H"""
    <.modal
      id={@modal_id}
      title="Node settings"
      subtitle={to_string(@node)}
      icon="hero-server-stack"
      max_width="max-w-lg"
    >
      <.form
        for={@form}
        id={@id <> "-form"}
        phx-submit={"change_node_settings" |> JS.push() |> hide_modal(@modal_id)}
      >
        <.input type="hidden" field={@form[:node]} id={"nodesettings_node_input#{@node}"} />
        <.input type="hidden" field={@form[:key]} id={"nodesettings_key_input#{@node}"} />
        <%!-- Live updates would reset the text being typed, so they are ignored until
             the saved address changes, which changes the id and replaces the field. --%>
        <div id={"#{@id}-field-#{:erlang.phash2(@settings.web_ui)}"} phx-update="ignore" data-modal-focus>
          <.input
            type="text"
            inputmode="url"
            autocomplete="off"
            label="Web UI address"
            field={@form[:val]}
            id={"web_ui_input#{@node}"}
            value={@settings.web_ui}
            placeholder="https://node.example:9443"
            bg_color="bg-primary"
            text_color="text-high-visibility"
            custom_classes="px-3 py-2 font-mono text-sm"
            aria-describedby={@id <> "-help"}
          />
        </div>
        <p id={@id <> "-help"} class="mt-2 text-xs leading-5 text-low-visibility">
          Adds a link to this node's own interface, such as Portainer. Leave it empty to remove the link.
        </p>

        <div class="mt-5 flex justify-end gap-2">
          <button
            id={@id <> "-cancel"}
            type="reset"
            class="btn-tertiary px-4 py-2 text-xs"
            phx-click={JS.exec("data-cancel", to: "##{@modal_id}")}
          >
            Cancel
          </button>
          <button id={@id <> "-save"} type="submit" class="btn-primary px-4 py-2 text-xs">Save</button>
        </div>
      </.form>
    </.modal>
    """
  end
end
