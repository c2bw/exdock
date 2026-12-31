defmodule Exdock.Server.Notifier.Message do
  @moduledoc """
  Formats structured domain events for notification delivery.
  """

  alias Exdock.Datetime
  alias Exdock.Domain.Repository
  alias Exdock.Domain.TagInfo

  @spec job_error(atom(), String.t(), boolean(), term(), term()) :: String.t()
  def job_error(name, id, automated, node, error) do
    "job_name=#{name} job_id=#{id} automated=#{automated} node=#{node} error=\"#{format_error(error)}\""
  end

  @spec container_status(term(), String.t(), atom(), term(), term()) :: String.t()
  def container_status(node, name, priority, old_status, new_status) do
    "node=#{node} container=#{name} priority=#{priority} changed from old=#{old_status} new=#{new_status}"
  end

  @spec repository_release(Repository.Release.t()) :: String.t()
  def repository_release(%Repository.Release{
        name: name,
        version: version,
        release_url: release_url,
        time_released: time_released
      }) do
    "name=#{name} version=#{version} release_url=#{release_url} time_released=\"#{Datetime.utc_to_timezone(time_released)}\""
  end

  @spec image_tag(TagInfo.t()) :: String.t()
  def image_tag(%TagInfo{
        tag: tag,
        platform: platform,
        latest_date: date,
        latest_digest: digest
      }) do
    "tag=#{tag} platform=#{platform} date=\"#{Datetime.utc_to_timezone(date)}\" digest=#{digest}"
  end

  # Job errors may be any term, so only interpolate values known to be text.
  defp format_error({outcome, %{request_failures: failures, worker_exits: exits}})
       when outcome in [:registry_fetch_failed, :registry_fetch_incomplete] do
    details =
      Enum.map(failures, &format_request_failure/1) ++
        Enum.map(exits, &"worker exit: #{format_error(&1)}")

    summary = if outcome == :registry_fetch_failed, do: "failed", else: "incomplete"
    "registry fetch #{summary}: #{Enum.join(details, "; ")}"
  end

  defp format_error(%Regc.Oci.Error{message: message, code: code, status: status}) when is_binary(message) do
    context = if status, do: "#{code}, status #{status}", else: "#{code}"
    "#{message} [#{context}]"
  end

  defp format_error(error) when is_exception(error), do: Exception.message(error)
  defp format_error(error) when is_atom(error), do: Atom.to_string(error)

  defp format_error(error) when is_binary(error) do
    if String.valid?(error), do: error, else: inspect(error)
  end

  defp format_error(error), do: inspect(error)

  defp format_request_failure(%{tag: tag, platform: platform, reason: reason}),
    do: "#{tag} (#{platform}): #{format_error(reason)}"
end
