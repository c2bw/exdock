defmodule ExdockWeb.SettingsControls do
  @moduledoc """
  Shared, accessible controls for boolean application settings.
  """

  use ExdockWeb, :html

  attr :id, :string, required: true
  attr :text, :string, required: true
  attr :enabled, :boolean, required: true
  attr :on_click, :string, required: true
  attr :setting_key, :string, required: true
  attr :description, :string, default: nil
  attr :target, :any, default: nil

  def toggle(assigns) do
    ~H"""
    <div id={@id <> "-row"} class="settings-row">
      <div class="min-w-0 flex-1">
        <p id={@id <> "-label"} class="settings-row-label">{@text}</p>
        <p :if={@description} id={@id <> "-description"} class="settings-row-description">{@description}</p>
      </div>

      <button
        id={@id}
        type="button"
        role="switch"
        class="settings-switch"
        phx-click={@on_click}
        phx-value-key={@setting_key}
        phx-value-val={to_string(!@enabled)}
        phx-target={@target}
        aria-checked={to_string(@enabled)}
        aria-labelledby={@id <> "-label"}
        aria-describedby={@description && @id <> "-description"}
      >
        <span class="settings-switch-thumb" aria-hidden="true"></span>
      </button>
    </div>
    """
  end
end
