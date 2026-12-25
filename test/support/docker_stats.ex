defmodule Exdock.TestSupport.DockerStats do
  @moduledoc "A Docker stats response, as the agent sends it."

  def sample(time, overrides \\ %{}) do
    Map.merge(
      %{
        "read" => DateTime.to_iso8601(time),
        "cpu_stats" => %{
          "cpu_usage" => %{"total_usage" => 3_000},
          "system_cpu_usage" => 20_000,
          "online_cpus" => 4,
          "throttling_data" => %{"throttled_time" => 7}
        },
        "precpu_stats" => %{"cpu_usage" => %{"total_usage" => 2_000}, "system_cpu_usage" => 10_000},
        "memory_stats" => %{"usage" => 1_000, "limit" => 8_000, "stats" => %{"inactive_file" => 400}},
        "blkio_stats" => %{
          "io_service_bytes_recursive" => [%{"op" => "read", "value" => 11}, %{"op" => "write", "value" => 22}]
        },
        "networks" => %{
          "eth0" => %{"rx_bytes" => 100, "tx_bytes" => 200},
          "eth1" => %{"rx_bytes" => 1, "tx_bytes" => 2}
        },
        "pids_stats" => %{"current" => 5}
      },
      overrides
    )
  end
end
