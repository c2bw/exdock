defmodule Exdock.Server.State.DatabaseFailureTest do
  use ExUnit.Case, async: false

  alias Exdock.{Repo, Runtime.Mutation}
  alias Exdock.Domain.UserSettings
  alias Exdock.Server.State
  alias Exdock.Server.State.ClientMessages
  alias Exdock.Server.State.ClientMessagesFixtures, as: Fixtures
  alias Exdock.Server.State.Storage

  @moduletag :tmp_dir
  @moduletag :capture_log

  # A real file, because the shared test database cannot be filled up.
  setup %{tmp_dir: tmp} do
    options = [name: nil, database: Path.join(tmp, "test.db"), pool: DBConnection.ConnectionPool, pool_size: 1, log: false]
    repo = start_supervised!({Repo, options})
    Repo.put_dynamic_repo(repo)
    for statement <- schema(), do: Repo.query!(statement)
    start_supervised!({Exdock.Database.Vault, name: Exdock.Database.Vault})

    user = UserSettings.default()
    state = %{Fixtures.base_state() | settings: %Storage.Settings{user: %{user.user => user}}}
    %{state: commit(state, Fixtures.node_refresh_message(Fixtures.container_result()))}
  end

  test "a full disk fails the refresh of a node, and the next one works again", %{state: state} do
    fill_disk()
    message = Fixtures.node_refresh_message(large_container())
    assert commit(state, message) == state
    assert_received {:effect, {:job_update, %{node: "node", error: {:persistence_failed, _reason}}}}

    free_disk()
    refute commit(state, message) == state
    assert_received {:effect, {:job_update, %{node: "node", error: nil}}}
  end

  test "a change of a setting that cannot be saved is refused", %{state: state} do
    Repo.query!("ALTER TABLE user_settings RENAME TO unavailable")
    {:ok, mutation} = Mutation.user_setting(:live_updates, false)
    assert {:error, reason, ^state} = State.Change.commit(state, mutation)
    assert inspect(reason) =~ "no such table"
  end

  test "a node connects although its saved data cannot be read", %{state: state} do
    Repo.query!("ALTER TABLE nodes RENAME TO unavailable")
    result = State.nodeup(state, "other", %{"platform" => "linux/amd64"})
    assert %{metadata: %{"platform" => "linux/amd64"}} = Storage.Nodes.get(result.state.cluster.storage, "other")
  end

  # The shared test database has all migrations already.
  defp schema do
    {:ok, migrated} = Exqlite.Sqlite3.open(Application.fetch_env!(:exdock, Repo)[:database], mode: :readonly)
    query = "SELECT sql FROM sqlite_master WHERE sql IS NOT NULL AND name NOT LIKE 'sqlite_%' ORDER BY type DESC"
    {:ok, statement} = Exqlite.Sqlite3.prepare(migrated, query)
    {:ok, rows} = Exqlite.Sqlite3.fetch_all(migrated, statement)
    :ok = Exqlite.Sqlite3.release(migrated, statement)
    :ok = Exqlite.Sqlite3.close(migrated)
    List.flatten(rows)
  end

  defp commit(state, message) do
    owner = self()
    runner = fn _state, effect -> effect |> List.wrap() |> Enum.each(&send(owner, {:effect, &1})) end
    ClientMessages.commit(state, message, ~U[2026-12-31 00:00:00Z], effect_runner: runner)
  end

  defp fill_disk do
    %{rows: [[pages]]} = Repo.query!("PRAGMA page_count")
    Repo.query!("PRAGMA max_page_count=#{pages}")
  end

  defp free_disk, do: Repo.query!("PRAGMA max_page_count=1000000")

  defp large_container do
    env = for _line <- 1..3000, do: Base.encode64(:crypto.strong_rand_bytes(60))
    container = Fixtures.container_result("other")
    %{container | name: "big", inspect: put_in(container.inspect, ["Config", "Env"], env)}
  end
end
