import Config

# config/runtime.exs is executed for all environments, including
# during releases. It is executed after compilation and before the
# system starts, so it is typically used to load production configuration
# and secrets from environment variables or elsewhere. Do not define
# any compile-time configuration in here, as it won't be applied.
# The block below contains prod specific runtime configuration.

# ## Using releases
#
# If you use `mix release`, you need to explicitly enable the server
# by passing the PHX_SERVER=true when you start it:
#
#     PHX_SERVER=true bin/exdock start
#
# Alternatively, you can use `mix phx.gen.release` to generate a `bin/server`
# script that automatically sets the env var above.
if System.get_env("PHX_SERVER") do
  config :exdock, ExdockWeb.Endpoint, server: true
end

config :exdock, ExdockWeb.Endpoint, http: [port: String.to_integer(System.get_env("PORT", "4000"))]

required_env = fn name ->
  case System.get_env(name) do
    value when is_binary(value) and value != "" ->
      value

    _ ->
      raise "environment variable #{name} is missing or empty"
  end
end

{db_vault_key, auth_key, ui_email, ui_password} =
  if config_env() == :prod do
    {
      required_env.("DB_VAULT_KEY"),
      required_env.("AUTH_KEY"),
      required_env.("UI_EMAIL"),
      required_env.("UI_PASSWORD")
    }
  else
    {
      System.get_env("DB_VAULT_KEY") || "XQFCebJgkWsiDd1gWs9K8sfBXXJpwgbxlUeIZ1J9bLY=",
      System.get_env("AUTH_KEY") || "example",
      System.get_env("UI_EMAIL") || "admin@example.com",
      System.get_env("UI_PASSWORD") || "admin"
    }
  end

db_vault_key =
  case Base.decode64(db_vault_key) do
    {:ok, key} when byte_size(key) == 32 ->
      db_vault_key

    _ ->
      raise "environment variable DB_VAULT_KEY must be a Base64-encoded 32-byte key"
  end

config :exdock, :db_vault_key, db_vault_key
config :exdock, :tcp_server_port, System.get_env("TCP_PORT", "5000") |> String.to_integer(10)
config :exdock, :auth_key, auth_key
config :exdock, :ui_email, ui_email
config :exdock, :ui_password, ui_password
config :exdock, :timezone, System.get_env("TZ") || "Etc/UTC"

git_check_interval = System.get_env("GIT_CHECK_INTERVAL_SECONDS", "180") |> String.to_integer()
if git_check_interval < 10, do: raise("GIT_CHECK_INTERVAL_SECONDS must be at least 10")
config :exdock, :gitops_interval_seconds, git_check_interval

metrics_interval_seconds =
  case Integer.parse(System.get_env("METRICS_INTERVAL_SECONDS", "10")) do
    # The range that agents accept
    {seconds, ""} when seconds in 5..3600 -> seconds
    _ -> raise "METRICS_INTERVAL_SECONDS must be a whole number of seconds from 5 to 3600"
  end

metrics_retention_days =
  case Integer.parse(System.get_env("METRICS_RETENTION_DAYS", "30")) do
    {days, ""} when days >= 1 -> days
    _ -> raise "METRICS_RETENTION_DAYS must be a whole number of days, at least 1"
  end

config :exdock, :metrics_interval_seconds, metrics_interval_seconds
config :exdock, :metrics_retention_days, metrics_retention_days

config :exdock, :github_api_token, System.get_env("GITHUB_API_TOKEN") || nil

# Comma-separated addresses of reverse proxies allowed to supply
# X-Forwarded-For for security-sensitive client identification.
trusted_proxy_ips =
  System.get_env("TRUSTED_PROXY_IPS", "")
  |> String.split(",", trim: true)
  |> Enum.map(fn address ->
    address = String.trim(address)

    case :inet.parse_address(String.to_charlist(address)) do
      {:ok, ip} -> ip
      {:error, _reason} -> raise "TRUSTED_PROXY_IPS contains an invalid IP address: #{inspect(address)}"
    end
  end)

config :exdock, :trusted_proxy_ips, trusted_proxy_ips

loki_url =
  case System.get_env("LOKI_URL", "") do
    "" -> nil
    url -> url
  end

config :exdock, :loki_url, loki_url

config :exdock, :logger, [
  {:handler, :glasgow, Glasgow,
   %{
     config: %{
       level: :info,
       url: loki_url,
       labels: [{"service_name", "exdock"}],
       metadata: [:exdock_type],
       # An unreachable Loki must not use up the time Docker gives the server to stop.
       shutdown_timeout: 3_000
     },
     formatter: Logger.Formatter.new(format: "\n$time [$level] $metadata$message\n"),
     filters: [notifier: {&Exdock.Server.Notifier.logger_filter/2, []}]
   }}
]

if config_env() == :prod do
  database_path =
    System.get_env("DATABASE_PATH") ||
      raise """
      environment variable DATABASE_PATH is missing.
      For example: /etc/exdock/exdock.db
      """

  config :exdock, Exdock.Repo,
    database: database_path,
    pool_size: String.to_integer(System.get_env("POOL_SIZE") || "5")

  config :exdock, :metrics_path, System.get_env("METRICS_PATH") || "/metrics"

  # The secret key base is used to sign/encrypt cookies and other secrets.
  # A default value is used in config/dev.exs and config/test.exs but you
  # want to use a different value for prod and you most likely don't want
  # to check this value into version control, so we use an environment
  # variable instead.
  secret_key_base =
    System.get_env("SECRET_KEY_BASE") ||
      raise """
      environment variable SECRET_KEY_BASE is missing.
      You can generate one by calling: mix phx.gen.secret
      """

  host = System.get_env("PHX_HOST") || "example.com"

  config :exdock, :dns_cluster_query, System.get_env("DNS_CLUSTER_QUERY")

  config :exdock, ExdockWeb.Endpoint,
    url: [host: host, port: 443, scheme: "https"],
    http: [
      # Enable IPv6 and bind on all interfaces.
      # Set it to  {0, 0, 0, 0, 0, 0, 0, 1} for local network only access.
      # See the documentation on https://bandit.hexdocs.pm/Bandit.html#t:options/0
      # for details about using IPv6 vs IPv4 and loopback vs public addresses.
      ip: {0, 0, 0, 0, 0, 0, 0, 0}
    ],
    secret_key_base: secret_key_base

  # ## SSL Support
  #
  # To get SSL working, you will need to add the `https` key
  # to your endpoint configuration:
  #
  #     config :exdock, ExdockWeb.Endpoint,
  #       https: [
  #         ...,
  #         port: 443,
  #         cipher_suite: :strong,
  #         keyfile: System.get_env("SOME_APP_SSL_KEY_PATH"),
  #         certfile: System.get_env("SOME_APP_SSL_CERT_PATH")
  #       ]
  #
  # The `cipher_suite` is set to `:strong` to support only the
  # latest and more secure SSL ciphers. This means old browsers
  # and clients may not be supported. You can set it to
  # `:compatible` for wider support.
  #
  # `:keyfile` and `:certfile` expect an absolute path to the key
  # and cert in disk or a relative path inside priv, for example
  # "priv/ssl/server.key". For all supported SSL configuration
  # options, see https://plug.hexdocs.pm/Plug.SSL.html#configure/1
  #
  # We also recommend setting `force_ssl` in your config/prod.exs,
  # ensuring no data is ever sent via http, always redirecting to https:
  #
  #     config :exdock, ExdockWeb.Endpoint,
  #       force_ssl: [hsts: true]
  #
  # Check `Plug.SSL` for all available options in `force_ssl`.
end

# Optional agent-listener identity. Without these files, the server generates
# a self-signed certificate at startup.
if cert = System.get_env("NODEWIRE_CERT_FILE") do
  key = System.fetch_env!("NODEWIRE_KEY_FILE")
  config :exdock, :agent_tls_options, certfile: String.to_charlist(cert), keyfile: String.to_charlist(key)
end
