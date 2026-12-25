defmodule Exdock.Repo.Migrations.AddContainerMetricsToUserSettings do
  use Ecto.Migration

  def change do
    alter table(:user_settings) do
      add :container_metrics, :boolean, null: false, default: false
    end
  end
end
