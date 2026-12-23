defmodule Exdock.Repo.Migrations.CreateGitopsTables do
  use Ecto.Migration

  def change do
    create table(:git_sources) do
      add :url, :string, null: false
      add :branch, :string, null: false
      add :username, :string
      add :token, :binary
      add :commit, :string
      add :commit_title, :string
      add :problems, {:array, :string}
      add :last_error, :text
      add :checked_at, :utc_datetime

      timestamps(type: :utc_datetime)
    end

    create unique_index(:git_sources, [:url, :branch])

    create table(:git_stacks) do
      add :source_id, references(:git_sources, on_delete: :delete_all), null: false
      add :node, :string, null: false
      add :project, :string, null: false
      add :path, :string, null: false
      # Version Git asks for
      add :tree, :string, null: false
      add :commit, :string, null: false
      add :files, :binary, null: false
      # Version last deployed by Exdock
      add :deployed_tree, :string
      add :deployed_commit, :string
      add :deployed_at, :utc_datetime
      add :services, {:array, :string}
      add :containers, {:array, :map}
      # Outcome of the last operation
      add :last_error, :text
      add :last_output, :text
      add :attempts, :integer, null: false, default: 0
      add :retry_at, :utc_datetime
      # Decisions made by the user
      add :paused, :boolean, null: false, default: false
      add :adopted, :boolean, null: false, default: false
      # The stack was deleted from Git
      add :gone, :boolean, null: false, default: false
      add :removal_approved, :boolean, null: false, default: true

      timestamps(type: :utc_datetime)
    end

    create unique_index(:git_stacks, [:node, :project])
    create index(:git_stacks, [:source_id])

    # Containers a user stopped. They stay stopped until the user starts them.
    create table(:git_stack_holds) do
      add :node, :string, null: false
      add :project, :string, null: false
      add :service, :string, null: false
      add :container, :string, null: false

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create unique_index(:git_stack_holds, [:node, :container])

    create table(:git_deployments) do
      add :node, :string, null: false
      add :project, :string, null: false
      add :reason, :string, null: false
      add :commit, :string
      add :error, :text
      add :image_changes, {:array, :map}

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create index(:git_deployments, [:node, :project])
  end
end
