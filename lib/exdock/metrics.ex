defmodule Exdock.Metrics do
  @moduledoc """
  History of what containers use, kept in a TempoDB database.

  A point has the measurement `container`, the tags `node`, `container` (its name)
  and `container_id`, and the fields below. Names and types of stored fields can
  never change, so only add new ones.

  Counters are stored as Docker reports them: they only grow, and start again from
  zero with the container. `Exdock.Metrics.History` turns them into rates.
  """

  @measurement "container"

  @fields [
    %{name: "cpu_percent", group: :gauges, label: "CPU use", detail: "100% is one full core", kind: :gauge, unit: :percent},
    %{name: "cpu_time_ns", group: :cpu, label: "CPU time", detail: "Cores in use on average", kind: :counter, unit: :nanocores},
    %{
      name: "cpu_throttled_ns",
      group: :cpu,
      label: "CPU throttling",
      detail: "Held back by a CPU limit",
      kind: :counter,
      unit: :nanoseconds_per_second
    },
    %{name: "cpu_count", group: :gauges, label: "CPUs", detail: "Available to the container", kind: :gauge, unit: :count},
    %{name: "memory_used_bytes", group: :gauges, label: "Memory used", detail: "Without file cache", kind: :gauge, unit: :bytes},
    %{
      name: "memory_cache_bytes",
      group: :gauges,
      label: "File cache",
      detail: "Memory that can be freed",
      kind: :gauge,
      unit: :bytes
    },
    %{
      name: "memory_limit_bytes",
      group: :gauges,
      label: "Memory limit",
      detail: "Of the container or the host",
      kind: :gauge,
      unit: :bytes
    },
    %{name: "pids", group: :gauges, label: "Processes", detail: "Processes and threads", kind: :gauge, unit: :count},
    %{name: "disk_read_bytes", group: :disk, label: "Disk read", detail: "All disks", kind: :counter, unit: :bytes_per_second},
    %{name: "disk_write_bytes", group: :disk, label: "Disk write", detail: "All disks", kind: :counter, unit: :bytes_per_second},
    %{
      name: "network_rx_bytes",
      group: :network,
      label: "Network down",
      detail: "All networks",
      kind: :counter,
      unit: :bytes_per_second
    },
    %{
      name: "network_tx_bytes",
      group: :network,
      label: "Network up",
      detail: "All networks",
      kind: :counter,
      unit: :bytes_per_second
    }
  ]

  @type unit :: :percent | :nanocores | :nanoseconds_per_second | :count | :bytes | :bytes_per_second
  @typedoc "Fields of a `group` are always measured together, and their charts have the same points."
  @type field :: %{name: String.t(), group: atom(), label: String.t(), detail: String.t(), kind: :gauge | :counter, unit: unit()}

  @spec fields() :: [field()]
  def fields, do: @fields

  @doc "Whether the sum over a time means something to people, as for bytes that were sent."
  @spec summable?(field()) :: boolean()
  def summable?(%{unit: unit}), do: unit == :bytes_per_second

  @spec measurement() :: String.t()
  def measurement, do: @measurement

  @doc "Seconds between two samples of a container, from `METRICS_INTERVAL_SECONDS`."
  @spec interval_seconds() :: pos_integer()
  def interval_seconds, do: Application.fetch_env!(:exdock, :metrics_interval_seconds)

  @doc "Days that points are kept, from `METRICS_RETENTION_DAYS`."
  @spec retention_days() :: pos_integer()
  def retention_days, do: Application.fetch_env!(:exdock, :metrics_retention_days)
end
