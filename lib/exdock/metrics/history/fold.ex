defmodule Exdock.Metrics.History.Fold do
  @moduledoc """
  One field on its way into chart buckets.

  The average of a bucket is `amount / weight`: a sum and a count for gauges, a rise
  and its seconds for counters. `previous` is the last value of a counter.
  """

  @enforce_keys [:kind, :bucket_us]
  defstruct [:kind, :bucket_us, :bucket, :previous, count: 0, times: 0, amount: 0, weight: 0, peak: 0, points: []]
end
