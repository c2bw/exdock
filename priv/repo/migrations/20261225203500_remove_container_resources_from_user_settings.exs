defmodule Exdock.Repo.Migrations.RemoveContainerResourcesFromUserSettings do
  use Ecto.Migration

  # Replaced by container_metrics, which stays off: it measures all the time and stores a history.
  def change do
    alter table(:user_settings) do
      remove :container_resources, :boolean, null: false, default: false
    end
  end
end
