defmodule ExdockWeb.FormatTest do
  use ExUnit.Case, async: true

  alias ExdockWeb.Format

  test "formats percentages with configurable precision" do
    assert Format.percentage(12.345) == "12.3%"
    assert Format.percentage(12.345, 2) == "12.35%"
  end

  test "describes past dates in the largest whole unit" do
    now = ~U[2026-12-22 12:00:00Z]

    assert Format.relative_date(~U[2026-12-22 01:00:00Z], now) == "today"
    assert Format.relative_date(~U[2026-12-22 13:00:00Z], now) == "today"
    assert Format.relative_date(~U[2026-12-21 12:00:00Z], now) == "1 day ago"
    assert Format.relative_date(~U[2026-10-21 12:00:00Z], now) == "2 months ago"
    assert Format.relative_date(~U[2024-12-01 12:00:00Z], now) == "2 years ago"
  end

  test "uses a placeholder for missing values" do
    assert Format.percentage(nil) == "-"
  end
end
