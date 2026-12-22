defmodule Exdock.ReadModel.ReleaseVersion do
  @moduledoc """
  Reads version numbers out of release names and image tags so they can be compared.

  Projects do not agree on one scheme, so this only accepts text that starts with
  a version (`v3.13.5`, `17.11-alpine`, `release-1.2`, `loki-3.7.1` for the project
  `loki`). Everything else, such as `latest`, is reported as `:error`.
  """

  @enforce_keys [:numbers, :prerelease?]
  defstruct [:numbers, :prerelease?]

  @type t :: %__MODULE__{numbers: [non_neg_integer(), ...], prerelease?: boolean()}

  @version ~r/^(?:release[-_\/]?|version[-_\/]?)?v?(\d+(?:\.\d+)*)(?:[-+_.a-z].*)?$/i
  @prerelease ~r/(?:^|[-.+_\/\d])(?:alpha|beta|rc|pre|preview|dev|develop|nightly|canary|snapshot|next|edge)(?![a-z])/i

  @spec parse(String.t(), String.t() | nil) :: {:ok, t()} | :error
  def parse(text, project \\ nil) when is_binary(text) do
    case Regex.run(@version, strip_project(text, project)) do
      [_all, numbers] ->
        {:ok,
         %__MODULE__{
           numbers: numbers |> String.split(".") |> Enum.map(&String.to_integer/1),
           prerelease?: prerelease?(text)
         }}

      nil ->
        :error
    end
  end

  @spec prerelease?(String.t()) :: boolean()
  def prerelease?(text) when is_binary(text), do: Regex.match?(@prerelease, text)

  @doc "Compares two versions. A pre-release comes before the release it leads to."
  @spec compare(t(), t()) :: :lt | :eq | :gt
  def compare(%__MODULE__{} = left, %__MODULE__{} = right) do
    case compare_numbers(left.numbers, right.numbers) do
      :eq -> compare_stage(left.prerelease?, right.prerelease?)
      order -> order
    end
  end

  @doc "Keeps the first `count` numbers, so `3.13.5` can be compared with the tag `3.13`."
  @spec truncate(t(), pos_integer()) :: t()
  def truncate(%__MODULE__{numbers: numbers} = version, count) when count > 0,
    do: %{version | numbers: Enum.take(numbers, count)}

  @spec precision(t()) :: pos_integer()
  def precision(%__MODULE__{numbers: numbers}), do: length(numbers)

  defp strip_project(text, project) when is_binary(project) and project != "" do
    prefix = String.downcase(project)

    if String.starts_with?(String.downcase(text), prefix),
      do: text |> String.slice(String.length(prefix)..-1//1) |> String.replace(~r/^[-_\/@]/, ""),
      else: text
  end

  defp strip_project(text, _project), do: text

  defp compare_numbers([], []), do: :eq
  defp compare_numbers([], right), do: compare_numbers([0], right)
  defp compare_numbers(left, []), do: compare_numbers(left, [0])
  defp compare_numbers([same | left], [same | right]), do: compare_numbers(left, right)
  defp compare_numbers([left | _], [right | _]) when left < right, do: :lt
  defp compare_numbers(_left, _right), do: :gt

  defp compare_stage(same, same), do: :eq
  defp compare_stage(true, false), do: :lt
  defp compare_stage(false, true), do: :gt
end
