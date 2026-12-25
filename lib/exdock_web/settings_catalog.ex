defmodule ExdockWeb.SettingsCatalog do
  @moduledoc """
  Presentation metadata for user-setting controls.

  Field identity remains owned by `Exdock.Settings.UserFieldCatalog`; this
  module adds the labels, events, and bounds needed by the web interface.
  """

  alias Exdock.Container.Policy
  alias Exdock.Settings.UserFieldCatalog

  @dashboard_toggles [
    {:live_updates, "Live Docker updates", "change_user_settings",
     "Show changes as soon as Docker reports them. Needs an up-to-date agent on each node."},
    {:pageload_node_refresh, "Refresh nodes on page load", "change_user_settings",
     "Ask every node for its containers when you open a page."},
    {:container_resources, "Container statistics", "change_user_settings",
     "Show the CPU and memory use of each container after a refresh."},
    {:container_metrics, "Metrics history", "change_user_settings",
     "Measure every running container regularly and keep the history for charts. Needs an up-to-date agent on each node."},
    {:rendering_statistics, "Rendering statistics", "toggle_rendering_statistics", "Show in the sidebar how fast pages load."}
  ]

  @update_toggles [
    {:gitops_enabled, "GitOps", "change_user_settings",
     "Deploy your stacks from Git. Containers keep running while this is off."},
    {:automation_enabled, "Automation", "change_user_settings",
     "Update containers and releases on the schedule of the Automation page."}
  ]

  @automation_toggles [
    {:automation_enabled, "Automation", "change_user_settings"},
    {:auto_update_releases, "Update releases", "change_user_settings"},
    {:auto_update_containers, "Update containers", "change_user_settings"}
  ]

  @type toggle :: %{
          key: UserFieldCatalog.key(),
          external: String.t(),
          label: String.t(),
          event: String.t(),
          description: String.t() | nil
        }

  @type threshold :: %{
          key: :auto_update_above,
          external: String.t(),
          label: String.t(),
          event: String.t(),
          min: non_neg_integer(),
          max: non_neg_integer()
        }

  @spec toggles(:dashboard | :updates | :automation) :: [toggle()]
  def toggles(:dashboard), do: Enum.map(@dashboard_toggles, &toggle/1)
  def toggles(:updates), do: Enum.map(@update_toggles, &toggle/1)
  def toggles(:automation), do: Enum.map(@automation_toggles, &toggle/1)

  @spec automation_threshold() :: threshold()
  def automation_threshold do
    %{
      key: :auto_update_above,
      external: UserFieldCatalog.external(:auto_update_above),
      label: "Update containers with priority above",
      event: "change_user_settings",
      min: Policy.min_update_threshold(),
      max: Policy.max_update_threshold()
    }
  end

  defp toggle({key, label, event}), do: toggle({key, label, event, nil})

  defp toggle({key, label, event, description}) do
    %{key: key, external: UserFieldCatalog.external(key), label: label, event: event, description: description}
  end
end
