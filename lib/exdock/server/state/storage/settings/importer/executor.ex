defmodule Exdock.Server.State.Storage.Settings.Importer.Executor do
  @moduledoc """
  Writes the sections of an import plan in one transaction.

  Entries overwrite stored ones. Everything the text does not mention stays: an
  export only covers the hosts, containers, and images Exdock had loaded.
  """

  alias Exdock.Server.State.Storage.Persistence.ContainerSettings
  alias Exdock.Server.State.Storage.Persistence.ImageMetadata
  alias Exdock.Server.State.Storage.Persistence.ImageSettings
  alias Exdock.Server.State.Storage.Persistence.Node, as: NodePersistence
  alias Exdock.Server.State.Storage.Persistence.UserSettings, as: UserSettingsPersistence
  alias Exdock.Server.State.Storage.Persistence.{BatchWriter, Result, Transaction}
  alias Exdock.Server.State.Storage.Settings.Importer.Plan
  alias Exdock.Domain

  @spec execute(Plan.t()) :: :ok | {:error, term()}
  def execute(%Plan{sections: sections}) do
    Transaction.run_each(sections, fn {field, data} ->
      case execute_section(field, data) do
        :ok -> :ok
        {:error, reason} -> {:error, {field, reason}}
      end
    end)
  end

  defp execute_section(:user_settings, settings) do
    settings
    |> UserSettingsPersistence.import(Domain.UserSettings.default_user())
    |> Result.normalize_write_result(:user_settings_import)
  end

  defp execute_section(:nodes_settings, entries) do
    persist_each(entries, :node_settings_import, fn {node, settings} -> NodePersistence.import_settings(settings, node) end)
  end

  defp execute_section(:repository_overrides, entries) do
    persist_each(entries, :image_metadata_import, fn {image_identifier, metadata} ->
      ImageMetadata.import(metadata, image_identifier)
    end)
  end

  defp execute_section(:containers_settings, entries) do
    persist_each(entries, :container_settings_import, fn {node, name, settings} ->
      ContainerSettings.import(settings, node, name)
    end)
  end

  defp execute_section(:images_settings, entries) do
    persist_each(entries, :image_settings_import, fn {node, id, settings} -> ImageSettings.import(settings, node, id) end)
  end

  defp persist_each(entries, operation, persist) do
    BatchWriter.persist_each(entries, fn entry ->
      entry |> persist.() |> Result.normalize_write_result(operation)
    end)
  end
end
