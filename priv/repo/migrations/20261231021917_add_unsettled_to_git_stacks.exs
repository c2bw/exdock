defmodule Exdock.Repo.Migrations.AddUnsettledToGitStacks do
  use Ecto.Migration

  def change do
    alter table(:git_stacks) do
      # An unfinished deployment may have left files or containers of another
      # version than the deployed one
      add :unsettled, :boolean, null: false, default: false
    end
  end
end
