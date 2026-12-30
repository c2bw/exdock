defmodule Exdock.ClientLib.Container.Recreator.ImageDefaults do
  @moduledoc """
  Separates the settings of a container from the defaults of its image.

  Docker copies the defaults of an image into every container that it creates, and
  does not record which values were set by the user. A replacement that asks for all
  of them again would run a new image with the command, variables, and labels of the
  old one. This module removes what the image provided, so that Docker fills in the
  defaults of the image that the replacement uses.

  A value that the user set to exactly the default of the image counts as a default.
  """

  alias DockerEngineAPI.Model.{ContainerCreateRequest, HealthConfig, ImageConfig}

  @doc "Removes the defaults of `image`, the image that the original container was created from."
  @spec remove(ContainerCreateRequest.t(), ImageConfig.t()) :: ContainerCreateRequest.t()
  def remove(%ContainerCreateRequest{} = request, %ImageConfig{} = image) do
    %{
      request
      | User: own(request."User", image."User"),
        WorkingDir: own(request."WorkingDir", image."WorkingDir"),
        StopSignal: own(request."StopSignal", image."StopSignal"),
        Shell: own(request."Shell", image."Shell"),
        Env: request."Env" && request."Env" -- (image."Env" || []),
        Labels: own_entries(request."Labels", image."Labels"),
        ExposedPorts: own_entries(request."ExposedPorts", image."ExposedPorts"),
        Volumes: own_entries(request."Volumes", image."Volumes"),
        Healthcheck: own_healthcheck(request."Healthcheck", image."Healthcheck")
    }
    |> remove_command(image)
  end

  defp own(value, value), do: nil
  defp own(value, _default), do: value

  defp own_entries(nil, _defaults), do: nil
  defp own_entries(entries, defaults), do: Map.reject(entries, &(&1 in (defaults || %{})))

  # Docker only uses the command of an image together with the image's entrypoint.
  defp remove_command(request, image) do
    entrypoint = request."Entrypoint" || []
    command = request."Cmd" || []
    image_entrypoint = image."Entrypoint" || []
    image_command = image."Cmd" || []

    cond do
      entrypoint == image_entrypoint and command == image_command ->
        %{request | Entrypoint: nil, Cmd: nil, ArgsEscaped: nil}

      # Without a command, Docker would add the one of the image.
      entrypoint == image_entrypoint and command != [] ->
        %{request | Entrypoint: nil}

      # Without an entrypoint, Docker would add the one of the image. This clears it.
      entrypoint == [] ->
        %{request | Entrypoint: [""]}

      true ->
        request
    end
  end

  # Docker fills in every missing part of a health check, except for the start interval.
  defp own_healthcheck(check, check), do: nil

  defp own_healthcheck(%HealthConfig{} = check, %HealthConfig{} = default) do
    Enum.reduce([:Test, :Interval, :Timeout, :StartPeriod, :Retries], check, fn part, check ->
      Map.update!(check, part, &own(&1, Map.fetch!(default, part)))
    end)
  end

  defp own_healthcheck(check, _default), do: check
end
