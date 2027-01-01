defmodule ExdockWeb.PageLive.SettingsPage do
  @moduledoc """
  Settings modal: grouped switches, and entries that open the larger editors.

  Changes are emitted as shared LiveView events handled by `CommonPageHandler`,
  which applies them through the server state owner.
  """

  use ExdockWeb, :html
  alias ExdockWeb.{SettingsCatalog, SettingsControls}

  attr :id, :string, required: true
  attr :configuration_form, :any, required: true
  attr :render?, :boolean, required: true
  attr :server_configuration, :any, required: true

  def render(assigns) do
    ~H"""
    <div id={@id}>
      <div class="settings-groups">
        <.group id="settings-updates" title="Deployments and updates">
          <.toggles controls={SettingsCatalog.toggles(:updates)} settings={@server_configuration.user_settings} />
          <.link id="manage-container-priorities-link" navigate={~p"/priorities"} class="settings-row settings-row--link">
            <.row_text label="Container priorities" description="Choose which containers are updated first." />
            <.icon name="hero-chevron-right" class="size-4 shrink-0 text-low-visibility" />
          </.link>
        </.group>

        <.group id="settings-dashboard" title="Dashboard">
          <.toggles controls={SettingsCatalog.toggles(:dashboard)} settings={@server_configuration.user_settings} />
        </.group>

        <.group id="settings-advanced" title="Advanced">
          <.modal_row
            id="manage-repository-overrides-button"
            modal="manage-repositories-overrides"
            label="Repository overrides"
            description="Correct where Exdock looks for the releases of an image."
          />
          <.modal_row
            id="manage-server-configuration-button"
            modal="manage-server-configuration"
            label="Import or export settings"
            description="View, copy, or change settings as JSON. Settings missing from the text are kept."
          />
        </.group>
      </div>

      <div :if={@render?}>
        <.modal
          id="manage-repositories-overrides"
          title="Repository overrides"
          subtitle="Map container images to their source repositories for release discovery and metadata."
          icon="hero-link"
          count={map_size(@server_configuration.repository_overrides)}
        >
          <.live_component
            module={ExdockWeb.PageLive.RepositoryOverridesManager}
            id="repositories-overrides-manager"
            modal_id="manage-repositories-overrides"
            repository_overrides={@server_configuration.repository_overrides}
          />
        </.modal>

        <.modal
          id="manage-server-configuration"
          title="Import or export settings"
          subtitle="Copy this text to keep a backup, or paste one to replace the current settings."
          icon="hero-code-bracket-square"
          max_width="max-w-3xl"
        >
          <.configuration form={@configuration_form} />
        </.modal>
      </div>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :title, :string, required: true
  slot :inner_block, required: true

  defp group(assigns) do
    ~H"""
    <section id={@id} aria-labelledby={@id <> "-title"}>
      <h3 id={@id <> "-title"} class="settings-group-title">{@title}</h3>
      <div class="settings-group">{render_slot(@inner_block)}</div>
    </section>
    """
  end

  attr :controls, :list, required: true
  attr :settings, :any, required: true

  defp toggles(assigns) do
    ~H"""
    <SettingsControls.toggle
      :for={control <- @controls}
      id={"settings-toggle-#{control.external}"}
      text={control.label}
      description={control.description}
      enabled={Map.fetch!(@settings, control.key)}
      on_click={control.event}
      setting_key={control.external}
    />
    """
  end

  attr :id, :string, required: true
  attr :modal, :string, required: true
  attr :label, :string, required: true
  attr :description, :string, required: true

  defp modal_row(assigns) do
    ~H"""
    <button id={@id} type="button" class="settings-row settings-row--link" phx-click={show_modal(@modal)}>
      <.row_text label={@label} description={@description} />
      <.icon name="hero-chevron-right" class="size-4 shrink-0 text-low-visibility" />
    </button>
    """
  end

  attr :label, :string, required: true
  attr :description, :string, required: true

  defp row_text(assigns) do
    ~H"""
    <span class="min-w-0 flex-1 text-left">
      <span class="settings-row-label block">{@label}</span>
      <span class="settings-row-description block">{@description}</span>
    </span>
    """
  end

  attr :form, :any, required: true

  defp configuration(assigns) do
    ~H"""
    <.form for={@form} id="server-configuration-import-form" phx-submit="import_server_configuration">
      <div class="settings-code-editor">
        <.keep_draft id="server-configuration-field" saved={@form[:server_configuration].value}>
          <.input
            type="textarea"
            field={@form[:server_configuration]}
            id="server_configuration_textarea"
            aria-label="Settings as JSON"
            placeholder="{}"
            bg_color="bg-primary"
            text_color="text-mid-visibility"
            custom_classes="settings-configuration-textarea h-[55dvh] overflow-auto border-0 p-3 text-start text-xs tracking-tight font-mono"
            spellcheck="false"
          />
        </.keep_draft>
      </div>

      <div class="mt-4 flex justify-end">
        <button id="import-server-configuration-button" type="submit" class="btn-primary px-4 py-2 text-xs">
          Import settings
        </button>
      </div>
    </.form>
    """
  end
end
