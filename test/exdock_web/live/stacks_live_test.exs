defmodule ExdockWeb.StacksLiveTest do
  use ExdockWeb.LiveCase

  import Exdock.GitOpsRuntimeFake, only: [report: 3, succeed: 4, fail: 4]

  alias Exdock.{GitOpsRuntimeFake, GitRepo}
  alias Exdock.GitOps.{Engine, Managed, Store}
  alias Exdock.Runtime.Command

  @moduletag :tmp_dir
  @moduletag :capture_log

  setup %{tmp_dir: tmp} do
    Application.put_env(:exdock, :gitops_cache_dir, Path.join(tmp, "cache"))
    start_supervised!({Exdock.Database.Vault, name: Exdock.Database.Vault})
    GitOpsRuntimeFake.install(self())

    on_exit(fn ->
      Application.delete_env(:exdock, :gitops_cache_dir)
      :persistent_term.erase(Managed)
      :persistent_term.erase(GitOpsRuntimeFake)
    end)

    tasks = start_supervised!(Task.Supervisor)

    engine =
      start_supervised!(
        {Engine, name: Engine, runtime: GitOpsRuntimeFake, tasks: tasks, interval: to_timeout(hour: 1), confirm_after: 0}
      )

    repo = GitRepo.create!(Path.join(tmp, "repo"))
    GitRepo.commit!(repo, %{"nas/web/compose.yaml" => "services: {app: {image: nginx}}"}, "add web")
    :ok = Exdock.GitOps.subscribe()
    %{engine: engine, repo: repo}
  end

  test "guides a new user to connect a repository", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/stacks")
    assert has_element?(view, "#stacks-no-repository")
    assert has_element?(view, "#repository-connect-form")

    view
    |> form("#repository-connect-form", source: %{url: "https://me:token@host/repo", branch: "main"})
    |> render_submit()

    assert has_element?(view, "#repository-connect-form", "must not contain credentials")
  end

  test "deploys, reports progress, and shows files and history", %{conn: conn, engine: engine, repo: repo} do
    connect!(conn, repo)
    {:ok, view, _html} = live(conn, ~p"/stacks")
    stack = Store.stack_for("nas", "web")
    status = "#stack-#{stack.id}-status"
    assert has_element?(view, status <> "[data-status=waiting_for_node]")

    report(engine, "nas", [])
    id = assert_command(:deploy_stack)
    assert has_element?(view, status <> "[data-status=deploying]")

    succeed(engine, id, "nas", result())
    assert has_element?(view, status <> "[data-status=synced]")

    {:ok, page, _html} = live(conn, ~p"/stacks/#{stack.id}")
    assert has_element?(page, "#stack-files details[data-path='compose.yaml']", "image: nginx")
    assert has_element?(page, "#stack-history li", "New version from Git")

    page |> element("#page-deploy-#{stack.id}") |> render_click()
    assert_command(:deploy_stack)
    assert has_element?(page, "#stack-status[data-status=deploying]")
  end

  test "dropdowns keep their state per stack through live updates", %{conn: conn, engine: engine, repo: repo} do
    GitRepo.commit!(repo, %{
      "nas/web/compose.yaml" => "services: {app: {image: nginx}}",
      "nas/db/compose.yaml" => "services: {app: {image: postgres}}"
    })

    connect!(conn, repo)
    report(engine, "nas", [])
    succeed(engine, assert_command(:deploy_stack), "nas", result())

    ids =
      for project <- ["web", "db"] do
        {:ok, page, _html} = live(conn, ~p"/stacks/#{Store.stack_for("nas", project).id}")
        refute has_element?(page, "details:not([phx-hook='CollapsibleState'])")

        page
        |> render()
        |> LazyHTML.from_fragment()
        |> LazyHTML.query("#stack-files details")
        |> LazyHTML.attribute("id")
      end

    assert [[web], [db]] = ids
    refute web == db
  end

  test "typed repository fields survive live updates, and a saved token is cleared", %{conn: conn, repo: repo} do
    connect!(conn, repo)
    {:ok, view, _html} = live(conn, ~p"/stacks")
    assert has_element?(view, "#repository-connect-form [phx-update=ignore] input[type=url]")
    assert has_element?(view, "#repository-connect-form [phx-update=ignore] input[type=password]")

    before = token_fields_id(view)
    view |> form("form[id$='-token-form']", source: %{token: "has space"}) |> render_submit()
    assert token_fields_id(view) == before
    view |> form("form[id$='-token-form']", source: %{token: "new-token"}) |> render_submit()
    refute token_fields_id(view) == before
  end

  test "shows a failure and lets the user retry", %{conn: conn, engine: engine, repo: repo} do
    connect!(conn, repo)
    report(engine, "nas", [])
    fail(engine, assert_command(:deploy_stack), "nas", "port is already allocated")
    {:ok, view, _html} = live(conn, ~p"/stacks")
    stack = Store.stack_for("nas", "web")
    assert has_element?(view, "#stack-#{stack.id}", "port is already allocated")
    view |> element("#stack-deploy-#{stack.id}") |> render_click()
    assert_command(:deploy_stack)
  end

  test "pauses and resumes", %{conn: conn, engine: engine, repo: repo} do
    connect!(conn, repo)
    report(engine, "nas", [])
    succeed(engine, assert_command(:deploy_stack), "nas", result())
    stack = Store.stack_for("nas", "web")
    {:ok, page, _html} = live(conn, ~p"/stacks/#{stack.id}")
    page |> element("#stack-pause") |> render_click()
    _ = :sys.get_state(engine)
    assert has_element?(page, "#stack-status[data-status=paused]")
    page |> element("#page-resume-#{stack.id}") |> render_click()
    _ = :sys.get_state(engine)
    refute has_element?(page, "#stack-status[data-status=paused]")
  end

  test "a takeover requires a preview and warns about data", %{conn: conn, engine: engine, repo: repo} do
    connect!(conn, repo)

    report(engine, "nas", [
      %{id: "x", name: "web-app-1", project: "web", service: "app", running?: true, exit_code: 0, restart: "always"}
    ])

    stack = Store.stack_for("nas", "web")
    {:ok, page, _html} = live(conn, ~p"/stacks/#{stack.id}")
    assert has_element?(page, "#stack-takeover-containers", "web-app-1")
    refute has_element?(page, "#stack-take-over")

    page |> element("#stack-preview") |> render_click()

    storage = [%{"service" => "app", "target" => "/data", "from" => "web_data", "to" => "other"}]
    data = %{"output" => " DRY-RUN MODE -  Container web-app-1  Recreate", "storage" => storage}
    succeed(engine, assert_command(:preview_stack), "nas", data)
    assert has_element?(page, "#stack-preview-storage", "web_data")
    refute has_element?(page, "#stack-preview-result pre", "DRY-RUN")

    page |> element("#stack-take-over") |> render_click()
    assert_command(:deploy_stack)
  end

  test "emptying a node asks before it removes anything", %{conn: conn, engine: engine, repo: repo} do
    connect!(conn, repo)
    report(engine, "nas", [])
    succeed(engine, assert_command(:deploy_stack), "nas", result())
    GitRepo.commit!(repo, %{"README.md" => "empty"})
    check!()
    stack = Store.stack_for("nas", "web")
    {:ok, view, _html} = live(conn, ~p"/stacks")
    assert has_element?(view, "#stack-#{stack.id}-status[data-status=confirm_removal]")
    view |> element("#stack-remove-#{stack.id}") |> render_click()
    assert_command(:remove_stack)
  end

  test "keeps the containers when the user prefers that", %{conn: conn, engine: engine, repo: repo} do
    connect!(conn, repo)
    report(engine, "nas", [])
    succeed(engine, assert_command(:deploy_stack), "nas", result())
    GitRepo.commit!(repo, %{"README.md" => "empty"})
    check!()
    stack = Store.stack_for("nas", "web")
    {:ok, view, _html} = live(conn, ~p"/stacks")
    view |> element("#stack-release-#{stack.id}") |> render_click()
    _ = :sys.get_state(engine)
    refute has_element?(view, "#stack-#{stack.id}")
    refute_received {:command, _id, %Command.Stack{action: :remove_stack}}
  end

  test "the page stays usable while GitOps is off and can turn it on", %{conn: conn, engine: engine, repo: repo} do
    :ok = subscribe_to_operations!()
    {:ok, _id} = Exdock.Operations.change_user_setting("gitops_enabled", "false")
    await_operation!(:change_user_setting)
    _ = :sys.get_state(engine)

    connect!(conn, repo)
    report(engine, "nas", [])
    {:ok, view, _html} = live(conn, ~p"/stacks")
    stack = Store.stack_for("nas", "web")
    assert has_element?(view, "#nav-stacks-index")
    assert has_element?(view, "#stack-#{stack.id}-status", "On hold")
    refute has_element?(view, "#stack-deploy-#{stack.id}")
    refute_received {:command, _id, %Command.Stack{action: :deploy_stack}}

    view |> element("#stacks-gitops-off-turn-on") |> render_click()
    await_operation!(:change_user_setting)
    wait_for_check()
    _ = :sys.get_state(engine)
    refute has_element?(view, "#stacks-gitops-off")
    assert_command(:deploy_stack)
  end

  test "credentials are saved but never shown", %{conn: conn, repo: repo} do
    connect!(conn, repo)
    [source] = Store.sources()
    {:ok, view, _html} = live(conn, ~p"/stacks")

    view
    |> form("#repository-#{source.id}-token-form", source: %{token: "glpat-secret", username: ""})
    |> render_submit()

    assert Store.source(source.id).token == "glpat-secret"
    refute render(view) =~ "glpat-secret"
  end

  test "saving without a token keeps the stored one", %{conn: conn, repo: repo} do
    connect!(conn, repo)
    [source] = Store.sources()
    {:ok, source} = Store.save_source(source, %{"token" => "stored", "username" => "deploy"})
    {:ok, view, _html} = live(conn, ~p"/stacks")
    form = "#repository-#{source.id}-token-form"
    assert has_element?(view, "#{form} input[name='source[username]'][value=deploy]")

    # Only the token is typed, so the username must survive as well.
    view |> form(form, source: %{token: "newer"}) |> render_submit()
    assert %{token: "newer", username: "deploy"} = Store.source(source.id)

    view |> form(form, source: %{token: "", username: "other"}) |> render_submit()
    assert %{token: "newer", username: "other"} = Store.source(source.id)
  end

  test "a stored token is only removed when asked", %{conn: conn, repo: repo} do
    connect!(conn, repo)
    [source] = Store.sources()
    {:ok, view, _html} = live(conn, ~p"/stacks")
    form = "#repository-#{source.id}-token-form"
    refute has_element?(view, "#{form} input[type=checkbox]")

    view |> form(form, source: %{token: "stored"}) |> render_submit()
    wait_for_check()
    assert has_element?(view, "#{form} input[type=checkbox]")
    view |> form(form, source: %{token: "", remove_token: "true"}) |> render_submit()
    assert Store.source(source.id).token == nil
  end

  test "a token never reaches the log when the database cannot be written", %{conn: conn, repo: repo} do
    connect!(conn, repo)
    [source] = Store.sources()
    {:ok, view, _html} = live(conn, ~p"/stacks")

    for action <- ["INSERT", "UPDATE"] do
      Exdock.Repo.query!(
        "CREATE TRIGGER blocked_#{action} BEFORE #{action} ON git_sources BEGIN SELECT RAISE(ABORT, 'disk is full'); END"
      )
    end

    log =
      ExUnit.CaptureLog.capture_log(fn ->
        view |> form("#repository-#{source.id}-token-form", source: %{token: "secret-1"}) |> render_submit()

        view
        |> form("#repository-connect-form", source: %{url: "https://host.test/a/b", branch: "main", token: "secret-2"})
        |> render_submit()
      end)

    refute log =~ "secret-"
    assert has_element?(view, "#repository-connect-form", "could not be saved")
  end

  test "an unknown stack leads back to the list", %{conn: conn} do
    assert {:error, {:live_redirect, %{to: "/stacks"}}} = live(conn, ~p"/stacks/999")
    assert {:error, {:live_redirect, %{to: "/stacks"}}} = live(conn, ~p"/stacks/x")
  end

  defp token_fields_id(view) do
    [id] =
      view
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("form[id$='-token-form'] [phx-update=ignore]")
      |> LazyHTML.attribute("id")

    id
  end

  defp connect!(conn, repo) do
    {:ok, view, _html} = live(conn, ~p"/stacks")
    view |> form("#repository-connect-form", source: %{url: "file://" <> repo, branch: "main"}) |> render_submit()
    wait_for_check()
  end

  defp check! do
    flush_overviews()
    :ok = Engine.check(:all)
    wait_for_check()
  end

  defp wait_for_check do
    receive do
      {:exdock_event, :stacks, _revision, %{data: %{sources: [%{checking?: false, checked_at: %DateTime{}}]}}} -> :ok
      {:exdock_event, :stacks, _revision, _data} -> wait_for_check()
    after
      5_000 -> flunk("the repository was not read")
    end
  end

  defp flush_overviews do
    receive do
      {:exdock_event, :stacks, _revision, _data} -> flush_overviews()
    after
      0 -> :ok
    end
  end

  defp assert_command(action) do
    assert_receive {:command, id, %Command.Stack{action: ^action}}, 1_000
    id
  end

  defp result do
    container = %{
      "id" => "1",
      "name" => "web-app-1",
      "service" => "app",
      "image" => "nginx",
      "image_id" => "sha256:1",
      "state" => "running",
      "restart" => "always",
      "exit_code" => 0
    }

    %{"project" => "web", "output" => "done", "services" => ["app"], "previous" => [], "containers" => [container]}
  end
end
