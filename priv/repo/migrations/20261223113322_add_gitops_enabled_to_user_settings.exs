defmodule Exdock.Repo.Migrations.AddGitopsEnabledToUserSettings do
  use Ecto.Migration

  def change do
    alter table(:user_settings) do
      add :gitops_enabled, :boolean, null: false, default: true
    end
  end
end
