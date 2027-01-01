defmodule ExdockWeb.HomepageLive.Index do
  @moduledoc """
  LiveView for the cluster homepage.

  The homepage shows aggregate node/container/image status, subscribes to the
  shared Exdock PubSub topic, and translates top-level container/image actions
  into jobs for the server dispatcher.
  """

  use ExdockWeb, :live_view

  use ExdockWeb.PageLive.LivePage.Use,
    title: "Home",
    load: [:nodes, :containers, :repositories, :cluster_info],
    refresh_cluster: true

  alias ExdockWeb.PageLive.Utils.IdUtils
  alias Exdock.ReadModel.Projections
  alias Exdock.Configuration
  alias Exdock.Datetime
  alias Exdock.Operations
  alias ExdockWeb.Commons.NodeSummary.ViewModel
  alias ExdockWeb.HomepageLive.{NodeCard, OfflineNodeCard, Overview, Presentation}
  alias ExdockWeb.PageLive.Utils.LiveOperation

  def bootstrap_page(_params, _session, socket, page) do
    assign(
      socket,
      :homepage_presentation,
      Presentation.build(page.cluster_info, page.containers_extended, page.containers)
    )
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.operational_page
      id="homepage-index"
      content_width={:wide}
      context={ExdockWeb.PageLive.LivePage.shell_context(assigns)}
    >
      <:aside>
        <ExdockWeb.HomepageLive.AsideUserInput.render
          id="aside-user-input"
          modals_to_render={@modals_to_render}
          active_modal_id={@active_modal_id}
          containers={@containers}
          containers_revision={Map.fetch!(@event_revisions, :containers)}
          containers_extended={@containers_extended}
          repositories={@repositories}
          clock_now={@page_clock_now}
        />
      </:aside>

      <Overview.render
        info={@cluster_info.info}
        nodes_count={length(@nodes_list)}
        missing={OfflineNodeCard.split(@cluster_info.offline, @page_clock_now)}
        fleet={@homepage_presentation.fleet}
        indicators={
          Map.new(@homepage_presentation.node_rows, fn {nodename, node_info} ->
            {nodename, ViewModel.indicators(node_info, Map.get(@nodes, nodename), @page_clock_now)}
          end)
        }
      />

      <ul id="node-cards" class="grid grid-cols-1 gap-4 xl:grid-cols-2">
        <OfflineNodeCard.render
          :for={{nodename, entry} <- Enum.sort(@cluster_info.offline)}
          id={IdUtils.create_id("offlinenode#{nodename}")}
          nodename={nodename}
          entry={entry}
          clock_now={@page_clock_now}
        />
        <NodeCard.render
          :for={{nodename, node_info} <- @homepage_presentation.node_rows}
          id={IdUtils.create_id("nodesummary#{nodename}")}
          nodename={nodename}
          node_settings={Configuration.node_settings(@server_configuration, nodename)}
          node_last_fetch={Datetime.get_node_last_fetch(@nodes, nodename)}
          live_updates={get_in(@nodes, [nodename, Access.key(:live_updates)])}
          node_info={node_info}
          cells={Presentation.cells(@homepage_presentation, nodename)}
          resource_rows={Map.get(@homepage_presentation.resource_rows, nodename, [])}
          resources_enabled?={@server_configuration.user_settings.container_metrics}
          clock_now={@page_clock_now}
        />
      </ul>

      <.empty_state
        :if={@homepage_presentation.node_rows == [] and @cluster_info.offline == %{}}
        id="no-nodes"
        icon="hero-server-stack"
        title="No nodes connected"
      >
        Start an Exdock agent on a Docker host with this server's address and auth key. It appears here as soon as it connects.
      </.empty_state>
    </Layouts.operational_page>
    """
  end

  def handle_page_broadcast({:cluster_info, payload}, socket) do
    {:ok, %{cluster_info: cluster_info}} = Projections.broadcast_assigns(:cluster_info, payload)

    assign(socket,
      cluster_info: cluster_info,
      homepage_presentation: Presentation.with_cluster_info(socket.assigns.homepage_presentation, cluster_info)
    )
  end

  def handle_page_broadcast({:containers, payload}, socket) do
    {:ok, container_assigns} = Projections.broadcast_assigns(:containers, payload)

    socket
    |> assign(container_assigns)
    |> assign(
      :homepage_presentation,
      Presentation.with_containers(
        socket.assigns.homepage_presentation,
        container_assigns.containers_extended,
        container_assigns.containers
      )
    )
  end

  def handle_page_broadcast(_message, _socket), do: :unhandled

  def handle_page_event("node_forget", %{"node" => node}, socket),
    do: LiveOperation.handle(socket, Operations.forget_node(node))

  def handle_page_event(_event, _params, _socket), do: :unhandled
end
