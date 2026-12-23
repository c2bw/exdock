defmodule Exdock.Database.MigrationsTest do
  # The rest of the suite uses a database that was migrated long ago, so only
  # this test notices when a new installation can no longer be set up.
  use ExUnit.Case, async: false

  alias Exdock.Repo

  @moduletag :tmp_dir

  test "an empty database can be migrated to the newest version", %{tmp_dir: dir} do
    options = [name: nil, database: Path.join(dir, "new.db"), pool: DBConnection.ConnectionPool, pool_size: 1, log: false]
    repo = start_supervised!({Repo, options})
    previous = Repo.put_dynamic_repo(repo)
    on_exit(fn -> Repo.put_dynamic_repo(previous) end)

    path = Application.app_dir(:exdock, "priv/repo/migrations")
    versions = Ecto.Migrator.run(Repo, path, :up, all: true, dynamic_repo: repo, log: false)

    assert length(versions) == length(Path.wildcard(Path.join(path, "*.exs")))
    assert %{rows: [["user"], ["pageload_node_refresh"] | _]} = Repo.query!("select name from pragma_table_info('user_settings')")

    Repo.query!("insert into users (email, hashed_password) values ('Admin@example.com', 'x')")
    assert %{rows: [[1]]} = Repo.query!("select count(*) from users where email = 'admin@example.com'")
  end
end
