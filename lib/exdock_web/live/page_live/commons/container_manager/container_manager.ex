defmodule ExdockWeb.Commons.ContainerManager do
  use ExdockWeb, :live_component
  alias Exdock.Container.LogLines
  alias Exdock.ReadModel.{Repository, RepositoryPage}
  alias ExdockWeb.Commons.ContainerManager
  alias ExdockWeb.Commons.ContainerManager.Presentation
  alias ExdockWeb.PageLive.Utils.ContainerSettingsEvents

  @impl true
  def update(assigns, socket) do
    socket =
      socket
      |> assign_new(:recreate_pull_image, fn -> false end)
      |> assign(assigns)
      |> assign_new(:action_form, fn -> action_form(false) end)
      |> reset_for_new_container()

    {:ok, socket}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div>
      <div :if={@render?}>
        <.modal id={@modal_id} show layout={:bare} max_width="max-w-6xl" panel_class="container-manager-modal">
          <.container_manager_data
            id={@component_id}
            modal_id={@modal_id}
            nodename={@nodename}
            container_name={@container_name}
            core={@core}
            extended={@extended}
            logs_form={@logs_form}
            release_data={@release_data}
            action_form={@action_form}
            myself={@myself}
            clock_now={@clock_now}
            tab={@tab}
            env_revealed?={@env_revealed?}
            raw_revealed?={@raw_revealed?}
          />
        </.modal>
      </div>
    </div>
    """
  end

  defp container_manager_data(assigns) do
    assigns =
      assigns
      |> assign(:release_data, normalize_release_data(assigns.release_data))
      |> assign(
        :presentation,
        Presentation.build(assigns.container_name, assigns.core, assigns.clock_now)
      )

    ~H"""
    <div id={@id <> "surface"} class="container-manager-surface">
      <h2 id={@modal_id <> "-title"} class="sr-only">Container manager for {@container_name}</h2>

      <p id={@modal_id <> "-description"} class="sr-only">
        Inspect and manage {@container_name} on {@nodename}.
      </p>

      <div class="flex-none border-b border-secondary bg-primary px-4 pb-4 pt-5 sm:px-5">
        <ContainerManager.Header.render
          id={@id <> "header"}
          nodename={@nodename}
          container_name={@container_name}
          core={@core}
          target={@myself}
        />
        <ContainerManager.UserActions.render
          id={@id}
          nodename={@nodename}
          container_name={@container_name}
          core={@core}
          action_form={@action_form}
          myself={@myself}
        />
      </div>

      <div class="container-manager-tabs" role="tablist" aria-label="Container details">
        <button
          :for={{tab, label, icon} <- tabs()}
          id={"#{@id}tab-#{tab}"}
          type="button"
          role="tab"
          class="container-manager-tab"
          aria-selected={to_string(@tab == tab)}
          aria-controls={"#{@id}panel-#{tab}"}
          phx-click="select_tab"
          phx-value-tab={tab}
          phx-target={@myself}
        >
          <.icon name={icon} class="size-4" /> {label}
          <span :if={tab == :releases and @release_data.releases != []} class="modal-count">
            {length(@release_data.releases)}
          </span>
        </button>
      </div>

      <div class="container-manager-panels">
        <.panel id={@id} tab={:overview} selected={@tab}>
          <div class="grid gap-4 lg:grid-cols-[minmax(0,1.2fr)_minmax(18rem,0.8fr)]">
            <section id={@id <> "status-panel"} aria-labelledby={@id <> "status-heading"}>
              <h3 id={@id <> "status-heading"} class="modal-section-title mb-2">Health & status</h3>
              <ContainerManager.InfoMessages.render messages={@presentation.info_messages} />
              <ContainerManager.StatusMessages.render id={@id <> "status"} presentation={@presentation} />
            </section>

            <section id={@id <> "resources-panel"} aria-labelledby={@id <> "resources-heading"}>
              <h3 id={@id <> "resources-heading"} class="modal-section-title mb-2">Live resources</h3>
              <ContainerManager.Resources.render core={@core} extended={@extended} />
            </section>
          </div>
        </.panel>

        <.panel id={@id} tab={:configuration} selected={@tab}>
          <ContainerManager.Configuration.render
            id={@id <> "configuration"}
            core={@core}
            clock_now={@clock_now}
            env_revealed?={@env_revealed?}
            raw_revealed?={@raw_revealed?}
            target={@myself}
          />
        </.panel>

        <.panel id={@id} tab={:logs} selected={@tab}>
          <ContainerManager.Logs.render
            id={@id <> "logs"}
            logs={@extended.logs}
            form={@logs_form}
          />
        </.panel>

        <.panel id={@id} tab={:releases} selected={@tab}>
          <div class="space-y-6">
            <.live_component
              module={ContainerManager.Releases}
              id={@id <> "releases"}
              repository_url={@core.repository_url}
              page={@release_data.page}
              releases={@release_data.releases}
              clock_now={@clock_now}
            />
            <section class="modal-card p-4">
              <ContainerManager.Repository.render id={@id} core={@core} />
            </section>
          </div>
        </.panel>

        <.panel id={@id} tab={:metrics} selected={@tab}>
          <.live_component
            module={ContainerManager.Metrics}
            id={@id <> "metrics"}
            nodename={@nodename}
            container_name={@container_name}
            active?={@tab == :metrics}
          />
        </.panel>
      </div>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :tab, :atom, required: true
  attr :selected, :atom, required: true
  slot :inner_block, required: true

  defp panel(assigns) do
    ~H"""
    <div
      id={"#{@id}panel-#{@tab}"}
      class="container-manager-panel"
      role="tabpanel"
      aria-labelledby={"#{@id}tab-#{@tab}"}
      hidden={@tab != @selected}
    >
      {render_slot(@inner_block)}
    </div>
    """
  end

  defp tabs do
    [
      {:overview, "Overview", "hero-signal"},
      {:configuration, "Configuration", "hero-adjustments-horizontal"},
      {:logs, "Logs", "hero-bars-3-bottom-left"},
      {:releases, "Releases", "hero-tag"},
      {:metrics, "Metrics", "hero-chart-bar"}
    ]
  end

  defp normalize_release_data(%Repository{page: page, releases: releases}) do
    %{page: page || %RepositoryPage{}, releases: releases || []}
  end

  defp normalize_release_data(_release_data), do: %{page: %RepositoryPage{}, releases: []}

  @impl true
  def handle_event("change_recreate_options", %{"image_pull" => image_pull}, socket) do
    socket =
      socket
      |> assign(:recreate_pull_image, image_pull == "true")
      |> assign_action_form()

    {:noreply, socket}
  end

  def handle_event("select_tab", %{"tab" => selected}, socket) do
    case Enum.find(tabs(), fn {tab, _label, _icon} -> to_string(tab) == selected end) do
      {tab, _label, _icon} -> {:noreply, assign(socket, :tab, tab)}
      nil -> {:noreply, socket}
    end
  end

  def handle_event("toggle_env", _params, socket), do: {:noreply, update(socket, :env_revealed?, &(not &1))}
  def handle_event("toggle_raw", _params, socket), do: {:noreply, update(socket, :raw_revealed?, &(not &1))}

  def handle_event("change_priority", params, socket) do
    result = ContainerSettingsEvents.change_priority(params)
    {:noreply, ContainerSettingsEvents.apply_priority_result(socket, result)}
  end

  def handle_event("change_auto_update", params, socket) do
    result = ContainerSettingsEvents.change_auto_update(params)
    {:noreply, ContainerSettingsEvents.apply_auto_update_result(socket, result)}
  end

  defp assign_action_form(socket),
    do: assign(socket, :action_form, action_form(socket.assigns.recreate_pull_image))

  # Environment values and the raw inspect output often hold credentials, so they
  # are only sent to the browser on request, and hidden again on the next open.
  defp reset_for_new_container(socket) do
    identity = {socket.assigns.nodename, socket.assigns.container_name, socket.assigns.render?}

    if socket.assigns[:identity] == identity do
      socket
    else
      socket
      |> assign(identity: identity, tab: :overview, env_revealed?: false, raw_revealed?: false)
      |> assign(
        :logs_form,
        to_form(%{
          "node" => to_string(socket.assigns.nodename),
          "container_name" => socket.assigns.container_name,
          "lines" => LogLines.default()
        })
      )
    end
  end

  defp action_form(pull_image), do: to_form(%{"image_pull" => to_string(pull_image)})
end
