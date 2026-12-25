defmodule Exdock.Repo.Migrations.AddLiveUpdatesToUserSettings do
  use Ecto.Migration

  def change do
    alter table(:user_settings) do
      add :live_updates, :boolean, null: false, default: true
    end
  end
end
