defmodule ExdockWeb.ReleasesLive.Components do
  @moduledoc "Small pieces shared by the release overview and the repository page."

  use ExdockWeb, :html

  alias Exdock.Datetime
  alias ExdockWeb.ReleasesLive.AsideInfo

  attr :repository, :map, required: true

  def provider_icon(assigns) do
    ~H"""
    <span class="grid size-9 shrink-0 place-items-center rounded-lg border border-secondary bg-primary">
      <%= if @repository.provider_icon do %>
        <img
          src={"/images/#{@repository.provider_icon}"}
          width="18"
          height="18"
          alt=""
          class={@repository.provider_icon == "github-mark.svg" && "invert"}
        />
      <% else %>
        <.icon name="hero-code-bracket" class="size-4 text-low-visibility" />
      <% end %>
    </span>
    """
  end

  attr :id, :string, required: true
  attr :repository, :map, required: true

  def refresh_button(assigns) do
    ~H"""
    <button
      id={@id}
      type="button"
      phx-click="repository_releases_fetch"
      phx-value-repository={@repository.url}
      aria-label={"Refresh #{@repository.label} releases"}
      title="Refresh releases"
      class="release-icon-button group/refresh"
    >
      <.icon name="hero-arrow-path" class="size-4 transition-transform duration-500 group-hover/refresh:rotate-90" />
    </button>
    """
  end

  attr :page, :map, required: true
  attr :clock_now, :any, required: true

  def checked(assigns) do
    ~H"""
    <span class="inline-flex items-center gap-1.5 text-xs text-low-visibility">
      <.icon
        name={AsideInfo.page_state_to_icon(AsideInfo.page_state(@page))}
        class={["size-3.5", AsideInfo.page_state_to_color(AsideInfo.page_state(@page))]}
      />
      <time
        :if={@page.last_check}
        data-role="repository-last-fetched"
        datetime={DateTime.to_iso8601(@page.last_check)}
        title={full_date(@page.last_check)}
      >
        Checked {@page.last_check |> Datetime.utc_to_timezone() |> Datetime.elapsed_since(@clock_now)} ago
      </time>
      <span :if={is_nil(@page.last_check)}>Not checked yet</span>
    </span>
    """
  end

  attr :release, :map, required: true
  attr :clock_now, :any, required: true

  def published(assigns) do
    ~H"""
    <time
      class="whitespace-nowrap text-xs tabular-nums text-low-visibility"
      datetime={DateTime.to_iso8601(@release.time_released)}
      title={full_date(@release.time_released)}
    >
      {@release.time_released |> Datetime.utc_to_timezone() |> Datetime.simple_diff(@clock_now)} ago
    </time>
    """
  end

  @doc "The repository without its host, which the provider logo already shows."
  @spec short_label(map()) :: String.t()
  def short_label(%{provider_icon: nil, label: label}), do: label
  def short_label(%{label: label}), do: label |> String.split("/", parts: 2) |> List.last()

  @spec newer_label(non_neg_integer()) :: String.t()
  def newer_label(0), do: "Image update available"
  def newer_label(1), do: "1 newer release"
  def newer_label(count), do: "#{count} newer releases"

  defp full_date(datetime), do: datetime |> Datetime.utc_to_timezone() |> Datetime.prettify()
end
