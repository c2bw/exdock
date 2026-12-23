defmodule ExdockWeb.Format do
  @moduledoc """
  Presentation-oriented value formatting shared by web components.
  """

  @day 86_400

  @doc "Describes a past date in the largest whole unit, such as `2 months ago`."
  @spec relative_date(DateTime.t(), DateTime.t()) :: String.t()
  def relative_date(%DateTime{} = date, %DateTime{} = now) do
    case div(DateTime.diff(now, date, :second), @day) do
      days when days < 1 -> "today"
      days when days < 31 -> ago(days, "day")
      days when days < 365 -> ago(div(days, 30), "month")
      days -> ago(div(days, 365), "year")
    end
  end

  defp ago(1, unit), do: "1 #{unit} ago"
  defp ago(count, unit), do: "#{count} #{unit}s ago"

  @spec percentage(float() | nil, non_neg_integer()) :: String.t()
  def percentage(value, decimals \\ 1)

  def percentage(nil, _decimals), do: "-"

  def percentage(value, decimals) do
    "#{Float.round(value, decimals)}%"
  end
end
