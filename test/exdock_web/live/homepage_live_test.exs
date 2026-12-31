defmodule ExdockWeb.HomepageLiveTest do
  use ExdockWeb.LiveCase

  import Phoenix.LiveViewTest

  alias Exdock.ReadModel.ClusterNode
  alias Exdock.Server.State.Storage.Persistence.Node, as: NodePersistence
  alias Exdock.Domain
  alias ExdockWeb.HomepageLiveTest.{AsideUserInputHarness, MassManagerHarness, RepositoryOverridesHarness}
  alias ExdockWeb.PageLive.Utils.IdUtils

  describe "homepage live view" do
    test "renders homepage shell and shared UI surface", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, "#app-shell")
      assert has_element?(view, "#app-navbar")
      assert has_element?(view, "#theme-toggle[phx-hook='DarkThemeToggle']")
      assert has_element?(view, "#theme-system[data-theme-option='system'][aria-pressed='true']")
      assert has_element?(view, "#theme-light[data-theme-option='light']")
      assert has_element?(view, "#theme-dark[data-theme-option='dark']")
      assert has_element?(view, "#homepage-index")
      assert has_element?(view, "#cluster-status-bar[aria-live='polite']")
      assert has_element?(view, "#cluster-status-button[aria-haspopup='dialog']")
      assert has_element?(view, "aside[aria-label='Cluster controls']")
      assert has_element?(view, "#homepage-registry-fetch-button")
      assert has_element?(view, "#homepage-node-refresh-button")
      assert has_element?(view, "#cluster-overview #overview-updates")
      assert has_element?(view, "#cluster-overview #overview-containers")
      assert has_element?(view, "#sidebar-footer nav[aria-label='Exdock resources']")
      assert has_element?(view, "#sidebar-about-button", "About")
      assert has_element?(view, "#sidebar-github-link", "GitHub")
      assert has_element?(view, "#about-page")
      assert has_element?(view, "#settings-page")
    end

    test "marks the current page and exposes the drawer and activity controls", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, "#nav-homepage-index[aria-current='page']")
      refute has_element?(view, "#nav-images-index[aria-current]")
      assert has_element?(view, "#sidebar-toggle[aria-controls='left-sidebar'][aria-expanded='false']")
      assert has_element?(view, "#left-sidebar nav[aria-label='Mobile navigation'] a[aria-current='page']")
      assert has_element?(view, "#activity-toggle[aria-controls='activity-panel']")
      assert has_element?(view, "#activity-panel #activity-log")
      assert has_element?(view, "#activity-panel[phx-click-away]")
      assert has_element?(view, "#left-sidebar #sidebar-activity")
      assert has_element?(view, "#sidebar-activity-open-detail")
      assert has_element?(view, "#activity-log-open-detail")
      # Outside both lists, so it opens while the panel is hidden.
      assert has_element?(view, "#log-component-modal")
      refute has_element?(view, "#activity-panel #log-component-modal")
      refute has_element?(view, "#left-sidebar #log-component-modal")

      view |> element("#sidebar-activity-open-detail") |> render_click()
      assert has_element?(view, "#log-modal-entries")
    end

    test "renders seeded node summary on load", %{conn: conn} do
      %{node: node} = seed_node()

      {:ok, view, _html} = live(conn, ~p"/")

      summary_id = IdUtils.create_id("nodesummary#{node}")
      node_settings_form_id = IdUtils.create_id("node-settings-component" <> summary_id) <> "-form"

      assert has_element?(view, "#homepage-index")
      assert has_element?(view, "#node-cards ##{summary_id}-header")
      refute has_element?(view, "#no-nodes")
      assert has_element?(view, "##{summary_id}-header p", node)
      assert has_element?(view, "##{node_settings_form_id}")
    end

    test "submits node settings through the rendered node form", %{conn: conn} do
      %{node: node} = seed_node()
      {:ok, view, _html} = live(conn, ~p"/")

      summary_id = IdUtils.create_id("nodesummary#{node}")
      node_settings_form_id = IdUtils.create_id("node-settings-component" <> summary_id) <> "-form"
      web_ui = "https://#{node}.example"
      subscribe_to_operations!()
      :ok = Exdock.Events.subscribe(:cluster)

      # The field keeps a draft through live updates until the saved address changes.
      field = "##{node_settings_form_id} [phx-update='ignore'] input[name='val']"
      assert has_element?(view, field)
      render_hook(view, "show_lazy_modal", %{"modal_id" => "settings-page"})
      assert has_element?(view, "#server-configuration-import-form [phx-update='ignore'] #server_configuration_textarea")

      view
      |> form("##{node_settings_form_id}", %{
        "node" => node,
        "key" => "web_ui",
        "val" => web_ui
      })
      |> render_submit()

      assert %{status: :completed} = await_operation!(:change_node_setting)
      configuration = Exdock.ReadModel.page([]).server_configuration
      assert Exdock.Configuration.node_settings(configuration, node).web_ui == web_ui

      # Wait for the broadcast with the saved address, then for the page to handle it.
      assert_receive {:exdock_event, :cluster, _revision,
                      %{source: :server_configuration, data: %{nodes_settings: %{^node => %{web_ui: ^web_ui}}}}},
                     1_000

      _ = :sys.get_state(Exdock.Server.Broadcast)
      _ = :sys.get_state(view.pid)
      assert has_element?(view, "#{field}[value='#{web_ui}']")
    end

    test "dispatches node/registry actions without leaving homepage", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, "#homepage-index")

      view
      |> element("#homepage-node-refresh-button")
      |> render_click()

      assert has_element?(view, "#homepage-index")

      view
      |> element("#homepage-registry-fetch-button")
      |> render_click()

      assert has_element?(view, "#homepage-index")
    end

    test "dispatches node-scoped summary actions without leaving homepage", %{conn: conn} do
      %{node: node} = seed_node()

      {:ok, view, _html} = live(conn, ~p"/")

      view
      |> element("button[phx-click='registry_fetch_node'][phx-value-nodename='#{node}']")
      |> render_click()

      assert has_element?(view, "#homepage-index")

      view
      |> element("button[phx-click='node_refresh'][phx-value-nodename='#{node}']")
      |> render_click()

      assert has_element?(view, "#homepage-index")
    end

    test "mass manager groups outdated running containers and emits bulk action payloads", %{conn: conn} do
      {:ok, view, _html} = live_isolated(conn, MassManagerHarness)

      assert has_element?(view, "#mass-manager-harness", "Mass Container Manager")
      assert has_element?(view, "#mass-container-manager-title")
      assert has_element?(view, "#mass-container-manager-description")
      assert has_element?(view, "#masscontainermanagerpriority4")
      assert has_element?(view, "#masscontainermanagerpriority4 tbody.first-row-divider-subtle")
      assert has_element?(view, "#masscontainermanagerpriority4 tbody tr[id]")
      assert has_element?(view, "button[aria-label='Pull']")
      assert has_element?(view, "button[aria-label='Recreate']")
      assert has_element?(view, "button[aria-label='Pull and recreate']")

      view
      |> element("button[aria-label='Pull']")
      |> render_click()

      assert has_element?(view, "#last-mass-manager-event", "image-pull:mass_node,repo/api:latest")

      view
      |> element("button[aria-label='Recreate']")
      |> render_click()

      assert has_element?(view, "#last-mass-manager-event", "container-recreate:mass_node,api:false")

      view
      |> element("button[aria-label='Pull and recreate']")
      |> render_click()

      assert has_element?(view, "#last-mass-manager-event", "container-recreate:mass_node,api:true")
    end

    test "an open mass manager follows changes of the containers", %{conn: conn} do
      start_supervised!({Exdock.Database.Vault, name: Exdock.Database.Vault})

      %{outdated_container: container, node: node} = ExdockWeb.ContainersLiveFixtures.seed_node_with_containers(running?: true)
      {:ok, view, _html} = live(conn, ~p"/")
      render_hook(view, "show_lazy_modal", %{"modal_id" => "mass-container-manager"})
      assert has_element?(view, "#mass-container-manager", container.name)

      # The container was updated, and is no longer in the list.
      send(
        view.pid,
        {:exdock_event, :containers, :erlang.unique_integer([:monotonic, :positive]) + 1_000_000,
         %{source: :containers, data: %{node => []}}}
      )

      refute has_element?(view, "#mass-container-manager", container.name)
    end

    test "mass manager accepts the homepage full-container snapshot", %{conn: conn} do
      {:ok, view, _html} = live_isolated(conn, AsideUserInputHarness)

      assert has_element?(view, "#masscontainermanagerpriority4")
      assert has_element?(view, "button[aria-label='Pull']")
    end

    test "renders repository override metadata as its URL", %{conn: conn} do
      {:ok, view, _html} = live_isolated(conn, RepositoryOverridesHarness)

      assert has_element?(view, "td", "alpine:latest")
      assert has_element?(view, "td", "https://github.com/alpine")
      assert has_element?(view, "#repository-overrides-manager")
      assert has_element?(view, "#repository-overrides tr[id]")
      assert has_element?(view, "#repository-overrides-import-form")
      assert has_element?(view, "#repository-overrides-import-button")
      assert has_element?(view, "#repository-overrides-import-form [phx-update='ignore'] #repositories_input")
    end

    test "submits repository overrides through the rendered settings form", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")

      image_name = "repo/form-import-#{System.unique_integer([:positive])}:latest"
      repository_url = "https://github.com/example/form-import"
      subscribe_to_operations!()

      view
      |> element("button[aria-label='Settings']")
      |> render_click()

      assert has_element?(view, "#repository-overrides-import-form")

      view
      |> form("#repository-overrides-import-form", %{
        "repositories_input" => "#{image_name} -> #{repository_url}"
      })
      |> render_submit()

      assert %{status: :completed} = await_operation!(:set_image_repository_urls)

      assert %{repository_url: ^repository_url} =
               Exdock.Server.State.Storage.Persistence.ImageMetadata.load(image_name)
    end
  end

  describe "offline nodes" do
    test "stay on the page, and the verdict names them first", %{conn: conn} do
      %{node: node} = seed_node()
      {:ok, view, _html} = live(conn, ~p"/")
      refute has_element?(view, "[data-offline-node]")

      disconnect(node, view)
      card = "#node-cards [data-offline-node='#{node}']"
      # Agents reconnect within seconds after an update.
      assert has_element?(view, card <> "[data-state=waiting]")
      refute has_element?(view, "#cluster-overview[data-tone=updated]")

      view = open_later(conn)
      assert has_element?(view, card <> "[data-state=offline]", "Offline")
      assert has_element?(view, "#cluster-overview[data-tone=problem] h1", "1 node is offline")
      refute has_element?(view, "#no-nodes")
    end

    test "leave the page when they are forgotten", %{conn: conn} do
      %{node: node} = seed_node()
      {:ok, view, _html} = live(conn, ~p"/")
      disconnect(node, view)
      view = open_later(conn)

      subscribe_to_operations!()
      view |> element("[data-offline-node='#{node}'] button[phx-value-node='#{node}']") |> render_click()
      assert %{status: :completed} = await_operation!(:forget_node)
      await_offline(view, [])
      refute has_element?(view, "[data-offline-node]")
      assert has_element?(view, "#no-nodes")
    end

    test "are never reported as up to date", %{conn: _conn} do
      info = %{
        containers: %{running: %{stacks_count: 1}, combined: %{stacks_count: 1}},
        images: %{in_use: %{images_count: 1}, combined: %{images_count: 1}}
      }

      assigns = %{info: info, nodes_count: 1, fleet: [{"web", [%{name: "app", state: :updated}]}], missing: {[], []}}

      tone = fn changes ->
        rendered = render_component(&ExdockWeb.HomepageLive.Overview.render/1, Map.merge(assigns, changes))
        rendered |> LazyHTML.from_fragment() |> LazyHTML.query("#cluster-overview") |> LazyHTML.attribute("data-tone")
      end

      assert tone.(%{}) == ["updated"]
      assert tone.(%{missing: {[], ["nas"]}}) == ["unknown"]
      assert tone.(%{missing: {["nas"], []}}) == ["problem"]
    end
  end

  defp disconnect(node, view) do
    :ok = Exdock.Events.subscribe(:cluster)
    :ok = Exdock.Runtime.Coordinator.node_is_down(node)
    await_offline(view, [node])
  end

  defp await_offline(view, nodes) do
    receive do
      {:exdock_event, :cluster, _revision, %{source: :cluster_info, data: %{offline: offline}}} ->
        if Map.keys(offline) == nodes, do: :sys.get_state(view.pid), else: await_offline(view, nodes)
    after
      1_000 -> flunk("the page was not told which nodes are offline")
    end
  end

  # Opens the page as if the nodes had gone offline ten minutes ago.
  defp open_later(conn) do
    since = DateTime.add(DateTime.utc_now(), -10, :minute)

    :sys.replace_state(Exdock.Runtime.Coordinator, fn state ->
      %{state | offline: Map.new(state.offline, fn {node, entry} -> {node, %{entry | since: since}} end)}
    end)

    {:ok, view, _html} = live(conn, ~p"/")
    view
  end

  test "one setting decides whether the cards show the use of a node", %{conn: conn} do
    %{node: node} = seed_node()
    card = "[id$=-resources].node-resources"
    {:ok, view, _html} = live(conn, ~p"/")
    refute has_element?(view, card)

    change = Exdock.Runtime.Mutation.user_setting!(:container_metrics, true)
    :ok = GenServer.call(Exdock.Runtime.Coordinator, {:commit_state_change, change})
    {:ok, view, _html} = live(conn, ~p"/")
    assert has_element?(view, "#node-cards", node)
    assert has_element?(view, card)
  end

  defp seed_node do
    node = "homepage-node-#{System.unique_integer([:positive])}"

    :ok =
      node
      |> Domain.Node.default()
      |> Domain.Node.set_fetched_at(DateTime.utc_now())
      |> NodePersistence.insert()

    :ok =
      Exdock.Runtime.Coordinator.node_is_up(
        node,
        %{"platform" => "linux/amd64"}
      )

    assert %ClusterNode{} =
             Exdock.ReadModel.page([:nodes]).nodes
             |> Map.fetch!(to_string(node))

    %{node: node}
  end
end
