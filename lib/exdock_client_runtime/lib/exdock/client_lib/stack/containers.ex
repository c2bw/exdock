defmodule Exdock.ClientLib.Stack.Containers do
  @moduledoc "Describes the containers that currently belong to a Compose project."

  alias Exdock.ClientLib.Stack.Project

  @project_label "com.docker.compose.project"
  @service_label "com.docker.compose.service"
  @oneoff_label "com.docker.compose.oneoff"

  @type t :: %{required(String.t()) => term()}

  @spec list(module(), String.t()) :: {:ok, [t()]} | {:error, String.t()}
  def list(cli, project) do
    filter = "label=#{@project_label}=#{project}"

    with {:ok, output} <- cli.run(["ps", "--all", "--quiet", "--no-trunc", "--filter", filter], stdout_only: true) do
      case String.split(output) do
        [] -> {:ok, []}
        ids -> inspect_all(cli, ids)
      end
    end
  end

  @spec protected?([t()]) :: boolean()
  def protected?(containers), do: Enum.any?(containers, &(&1["protected"] or own_container?(&1["id"])))

  @doc "Removes agent-only details before the containers are sent to the server."
  @spec to_wire([t()]) :: [t()]
  def to_wire(containers),
    do: Enum.map(containers, &Map.take(&1, ["id", "name", "service", "image", "image_id", "state", "restart", "exit_code"]))

  # A container can disappear between listing and inspecting it. Docker still
  # prints the others, so the output is used even when the command fails.
  defp inspect_all(cli, ids) do
    {_status, output} = cli.run(["container", "inspect" | ids], stdout_only: true)

    case JSON.decode(output) do
      {:ok, containers} when is_list(containers) ->
        {:ok, containers |> Enum.map(&describe/1) |> Enum.reject(& &1["oneoff"]) |> Enum.sort_by(& &1["name"])}

      _invalid ->
        {:error, "Docker did not describe the stack's containers"}
    end
  end

  defp describe(container) do
    labels = get_in(container, ["Config", "Labels"]) || %{}

    %{
      "id" => container["Id"],
      "name" => String.trim_leading(container["Name"] || "", "/"),
      "service" => labels[@service_label],
      "image" => get_in(container, ["Config", "Image"]),
      "image_id" => container["Image"],
      "state" => get_in(container, ["State", "Status"]),
      "exit_code" => get_in(container, ["State", "ExitCode"]),
      "restart" => get_in(container, ["HostConfig", "RestartPolicy", "Name"]),
      "mounts" => mounts(container["Mounts"] || []),
      "protected" => Project.protected_labels?(labels),
      "oneoff" => labels[@oneoff_label] == "True"
    }
  end

  defp mounts(mounts) do
    for %{"Destination" => target} = mount <- mounts, into: %{} do
      {target, if(mount["Type"] == "volume", do: mount["Name"], else: mount["Source"])}
    end
  end

  # Docker uses the short container id as the default hostname.
  defp own_container?(id) do
    case System.get_env("HOSTNAME") do
      hostname when is_binary(hostname) and byte_size(hostname) == 12 -> String.starts_with?(id, hostname)
      _other -> false
    end
  end
end
