defmodule Exdock.GitOps.SyncTest do
  use Exdock.DataCase

  alias Exdock.GitOps.{Git, Layout, Source, Stack, Store, Sync}
  alias Exdock.GitRepo

  @moduletag :tmp_dir

  setup %{tmp_dir: tmp} do
    Application.put_env(:exdock, :gitops_cache_dir, Path.join(tmp, "cache"))
    start_supervised!({Exdock.Database.Vault, name: Exdock.Database.Vault})

    on_exit(fn ->
      Application.delete_env(:exdock, :gitops_cache_dir)
      :persistent_term.erase(Exdock.GitOps.Managed)
    end)

    repo = GitRepo.create!(Path.join(tmp, "repo"))
    {:ok, source} = Store.save_source(%Source{}, %{"url" => "file://" <> repo, "branch" => "main"})
    %{repo: repo, source: source}
  end

  test "stores each stack with its files and commit", %{repo: repo, source: source} do
    commit =
      GitRepo.commit!(
        repo,
        %{
          "nas/web/compose.yaml" => "services: {}",
          "nas/web/conf/app.conf" => "a=1",
          "nas/web/run.sh" => {:executable, "#!/bin/sh"},
          "nas/docs/notes.txt" => "not a stack",
          "README.md" => "hello"
        },
        "add web"
      )

    assert {:ok, %Source{commit: ^commit, commit_title: "add web", problems: [], last_error: nil}} = Sync.run(source)
    assert [%Stack{node: "nas", project: "web", path: "nas/web", commit: ^commit} = stack] = Store.stacks()

    assert stack.id |> Store.files() |> Enum.map(&{&1["path"], &1["content"], &1["executable"]}) |> Enum.sort() == [
             {"compose.yaml", "services: {}", false},
             {"conf/app.conf", "a=1", false},
             {"run.sh", "#!/bin/sh", true}
           ]
  end

  test "files are encrypted in the database", %{repo: repo, source: source} do
    GitRepo.commit!(repo, %{"nas/web/compose.yaml" => String.duplicate("plain-marker ", 3)})
    {:ok, _} = Sync.run(source)
    assert %{rows: [[raw]]} = Repo.query!("SELECT files FROM git_stacks")
    refute raw =~ "plain-marker"
  end

  test "a commit elsewhere in the repository leaves the stack's version alone", %{repo: repo, source: source} do
    GitRepo.commit!(repo, %{"nas/web/compose.yaml" => "a"})
    {:ok, _} = Sync.run(source)
    [%{tree: tree}] = Store.stacks()

    commit = GitRepo.commit!(repo, %{"nas/web/compose.yaml" => "a", "nas/db/compose.yaml" => "b"})
    {:ok, _} = Sync.run(source)
    assert %{tree: ^tree, commit: ^commit} = Store.stack_for("nas", "web")

    GitRepo.commit!(repo, %{"nas/web/compose.yaml" => "changed", "nas/db/compose.yaml" => "b"})
    {:ok, _} = Sync.run(source)
    assert Store.stack_for("nas", "web").tree != tree
  end

  test "an unreachable repository or branch changes nothing", %{repo: repo, source: source} do
    GitRepo.commit!(repo, %{"nas/web/compose.yaml" => "a"})
    {:ok, source} = Sync.run(source)
    File.rename!(repo, repo <> "-gone")
    assert {:error, message} = Sync.run(source)
    assert Store.source(source.id).last_error == message
    assert [%Stack{gone: false}] = Store.stacks()

    File.rename!(repo <> "-gone", repo)
    GitRepo.git!(repo, ["branch", "-m", "other"])
    assert {:error, "The branch does not exist in this repository"} = Sync.run(source)
    assert [%Stack{gone: false}] = Store.stacks()
  end

  test "a stack that became invalid is reported instead of removed", %{repo: repo, source: source} do
    GitRepo.commit!(repo, %{"nas/web/compose.yaml" => "a"})
    {:ok, source} = Sync.run(source)
    deployed!("web")
    GitRepo.commit!(repo, %{"nas/web/compose.yaml" => "a", "nas/web/link" => {:link, "/etc/passwd"}})

    assert {:ok, %Source{problems: ["nas/web: link is a symbolic link, which is not supported"]}} = Sync.run(source)
    assert %Stack{gone: false} = Store.stack_for("nas", "web")
  end

  test "a stack folder replaced by a link or submodule is reported instead of removed", %{repo: repo, source: source} do
    GitRepo.commit!(repo, %{"nas/web/compose.yaml" => "a", "nas/db/compose.yaml" => "b"})
    {:ok, source} = Sync.run(source)
    deployed!("web")
    deployed!("db")

    # Links elsewhere in the repository are nobody's stack.
    GitRepo.commit!(repo, %{
      "shared/web/compose.yaml" => "a",
      "nas/web" => {:link, "../shared/web"},
      "nas/latest" => {:link, "db"},
      "nas/db/compose.yaml" => "b"
    })

    for _check <- 1..2 do
      assert {:ok, %Source{problems: ["nas/web: the folder is a symbolic link, which is not supported"]}} = Sync.run(source)
      assert %Stack{gone: false} = Store.stack_for("nas", "web")
    end

    # Deleting the link deletes the stack.
    GitRepo.commit!(repo, %{"nas/db/compose.yaml" => "b"})
    assert {:ok, %Source{problems: []}} = Sync.run(source)
    assert %Stack{gone: true} = Store.stack_for("nas", "web")
  end

  test "a submodule in place of a stack is not a deleted stack" do
    entry = %{type: :submodule, mode: "160000", id: "abc", size: 0, path: "nas/web"}

    assert %{stacks: [], rejected: [%{node: "nas", project: "web", reason: "the folder is a submodule" <> _}]} =
             Layout.read([entry], [{"nas", "web"}])

    assert %{stacks: [], rejected: []} = Layout.read([entry], [])
  end

  test "deleting one of several stacks allows its removal", %{repo: repo, source: source} do
    GitRepo.commit!(repo, %{"nas/web/compose.yaml" => "a", "nas/db/compose.yaml" => "b"})
    {:ok, source} = Sync.run(source)
    deployed!("web")
    deployed!("db")
    GitRepo.commit!(repo, %{"nas/db/compose.yaml" => "b"})
    {:ok, _} = Sync.run(source)
    assert %Stack{gone: true, removal_approved: true} = Store.stack_for("nas", "web")
    assert %Stack{gone: false} = Store.stack_for("nas", "db")
  end

  test "a commit that empties a node needs approval, and only once", %{repo: repo, source: source} do
    GitRepo.commit!(repo, %{"nas/web/compose.yaml" => "a", "nas/db/compose.yaml" => "b"})
    {:ok, source} = Sync.run(source)
    deployed!("web")
    deployed!("db")
    GitRepo.commit!(repo, %{"nas-renamed/web/compose.yaml" => "a"})
    {:ok, source} = Sync.run(source)

    for project <- ["web", "db"],
        do: assert(%Stack{gone: true, removal_approved: false} = Store.stack_for("nas", project))

    Store.update_stack(Store.stack_for("nas", "web"), removal_approved: true)
    GitRepo.commit!(repo, %{"nas-renamed/web/compose.yaml" => "b"})
    {:ok, source} = Sync.run(source)
    assert %Stack{removal_approved: true} = Store.stack_for("nas", "web")
    assert %Stack{removal_approved: false} = Store.stack_for("nas", "db")

    GitRepo.commit!(repo, %{"nas/db/compose.yaml" => "b"})
    {:ok, _} = Sync.run(source)
    assert %Stack{gone: false, removal_approved: true} = Store.stack_for("nas", "db")
  end

  test "two repositories cannot define the same stack", %{tmp_dir: tmp, repo: repo, source: source} do
    GitRepo.commit!(repo, %{"nas/web/compose.yaml" => "a"})
    {:ok, _} = Sync.run(source)
    other = GitRepo.create!(Path.join(tmp, "other"))
    GitRepo.commit!(other, %{"nas/web/compose.yaml" => "b"})
    {:ok, second} = Store.save_source(%Source{}, %{"url" => "file://" <> other, "branch" => "main"})
    assert {:ok, %Source{problems: [problem]}} = Sync.run(second)
    assert problem =~ "another repository"
    assert [%{"content" => "a"}] = Store.files(Store.stack_for("nas", "web").id)
  end

  test "rejects addresses that are unsafe or carry credentials" do
    for url <- ["ssh://host/repo", "ext::sh -c id", "https://user:pw@host/r", "--upload-pack=x", "https://host"],
        do: refute(Source.changeset(%Source{}, %{"url" => url, "branch" => "main"}).valid?)

    for branch <- ["--force", "a..b", "a b", "x/"],
        do: refute(Source.changeset(%Source{}, %{"url" => "https://host/r", "branch" => branch}).valid?)

    assert Source.changeset(%Source{}, %{"url" => "https://gitlab.com/me/homelab.git", "branch" => "release/1.x"}).valid?
  end

  test "reads names that contain spaces from the listing" do
    assert [%{type: :blob, size: 3, path: "a b/c"}, %{type: :tree, size: 0, path: "d"}] =
             Git.parse_listing("100644 blob abc       3\ta b/c\0" <> "040000 tree def       -\td\0")
  end

  defp deployed!(project) do
    stack = Store.stack_for("nas", project)
    Store.update_stack(stack, deployed_tree: stack.tree, adopted: true)
  end
end
