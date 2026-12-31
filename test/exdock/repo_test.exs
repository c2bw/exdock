defmodule Exdock.RepoTest do
  use ExUnit.Case, async: true

  alias Exdock.Repo

  @moduletag :tmp_dir

  # The sandbox of the other tests hides how connections wait for each other.
  setup %{tmp_dir: tmp} do
    options = [name: nil, database: Path.join(tmp, "test.db"), pool: DBConnection.ConnectionPool, log: false]

    # Two connections that open a new file at once can get in each other's way.
    Repo.put_dynamic_repo(start_supervised!({Repo, [pool_size: 1] ++ options}, id: :create))
    Repo.query!("CREATE TABLE entries (value INTEGER)")
    stop_supervised!(:create)

    repo = start_supervised!({Repo, [pool_size: 2] ++ options})
    Repo.put_dynamic_repo(repo)
    %{repo: repo}
  end

  test "a transaction that reads before it writes is not refused because of another write", %{repo: repo} do
    owner = self()

    transaction =
      Task.async(fn ->
        Repo.put_dynamic_repo(repo)

        Repo.transaction(fn ->
          Repo.query!("SELECT * FROM entries")
          send(owner, :has_read)

          # The other write either comes in between, or waits for this transaction.
          receive do
            :other_write_done -> :ok
          after
            200 -> :ok
          end

          Repo.query!("INSERT INTO entries VALUES (1)")
        end)
      end)

    assert_receive :has_read, 1_000
    Repo.query!("INSERT INTO entries VALUES (2)")
    send(transaction.pid, :other_write_done)

    assert {:ok, _result} = Task.await(transaction)
    assert %{rows: [[2]]} = Repo.query!("SELECT count(*) FROM entries")
  end
end
