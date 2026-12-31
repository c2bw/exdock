# Configuration

Exdock is configured with environment variables. Set them in `.env` and apply them
with `docker compose up -d`. `docker compose restart` does **not** read `.env`
again.

Everything else, such as schedules and priorities, is set in the dashboard.

## Required

| Variable | Purpose |
| --- | --- |
| `UI_EMAIL`, `UI_PASSWORD` | Login of the administrator, applied when the server starts |
| `SECRET_KEY_BASE` | Signs browser sessions. `openssl rand -hex 64` |
| `DB_VAULT_KEY` | Encrypts container settings and Git tokens in the database. `openssl rand -base64 32` |
| `AUTH_KEY` | Shared by the server and all agents. `openssl rand -hex 32` |
| `NODE_NAME` | Name of the Docker host, unique for each agent |
| `EXDOCK_IMAGE_PREFIX`, `EXDOCK_RELEASE_TAG` | Which published images to run. Not used when building from source |

**Never change `DB_VAULT_KEY` of an existing database.** What is already encrypted
cannot be read with another key. Back it up together with the database.

## Common server settings

The included Compose files pass these to the server.

| Variable | Default | Purpose |
| --- | --- | --- |
| `PHX_HOST` | `localhost` | Host name in the browser's address bar |
| `UI_PORT` | `4000` | Port of the dashboard on the host |
| `TZ` | `Etc/UTC` | Time zone of schedules and dates |
| `GIT_CHECK_INTERVAL_SECONDS` | `180` | How often Git is checked for new commits, at least `10` |
| `METRICS_INTERVAL_SECONDS` | `10` | How often containers are measured while **Metrics** is on, from `5` to `3600` |
| `METRICS_RETENTION_DAYS` | `30` | How many days the metrics history is kept, at least `1`. A lower value deletes older data for good after a restart. The charts show at most the last 30 days |
| `SOPS_AGE_KEY` | | Key that decrypts [secrets in Git](GITOPS.md#secrets) |

## Optional server settings

| Variable | Purpose |
| --- | --- |
| `TRUSTED_PROXY_IPS` | IP addresses of your reverse proxies, separated by commas. Login limits then use the visitor's address |
| `GITHUB_API_TOKEN` | Raises GitHub's limit for release lookups |
| `METRICS_PATH` | Folder of the metrics history, `/metrics` by default. Not on a network file system |
| `ERL_FLAGS` | Options for the Erlang VM. The server uses four threads of each kind to save memory; `+S 8:8 +SDcpu 8:8 +SDio 8` gives it eight |
| `LOKI_URL` | Sends notifications to a Loki server, for example `http://loki:3100`. User names and passwords in the address are not supported |
| `NODEWIRE_CERT_FILE`, `NODEWIRE_KEY_FILE` | Own certificate and key for the agent port, as paths inside the container |

Compose only passes on variables that are listed in the Compose file. To use one of
these, create `compose.override.yml`:

```yaml
services:
  server:
    environment:
      GITHUB_API_TOKEN: "${GITHUB_API_TOKEN}"
```

Then add the file to `COMPOSE_FILE` in `.env`, separated by a colon:

```dotenv
COMPOSE_FILE=compose.release.yml:compose.override.yml
GITHUB_API_TOKEN=your-token
```

## Agent

| Variable | Default | Purpose |
| --- | --- | --- |
| `NODE_NAME` | | Unique name of this host |
| `SERVER_HOST` | `localhost` | Address of the server. Inside a container, `localhost` is the container itself |
| `SERVER_PORT` | `5000` | Agent port of the server |
| `AUTH_KEY` | | The same value as on the server |
| `STACKS_DIR` | `/opt/exdock/stacks` | Folder for [stacks from Git](GITOPS.md), mounted at the same path |
| `RECREATE_READINESS_TIMEOUT_MS` | `30000` | How long a recreated container may take to become ready before the original is restored. A container whose health check needs longer to decide gets that time: start period plus retries × (interval + timeout). `0` turns the check off |
| `ERL_FLAGS` | | Options for the Erlang VM. The agent uses two threads of each kind to save memory; `+S 4:4 +SDcpu 4:4 +SDio 4` gives it four |

## Remote Erlang console

`bin/exdock rpc` and `bin/exdock remote` are for debugging and are off by default.
They need Erlang distribution, which opens ports in the container and lets everyone
with the cookie run any code in the server. The cookie inside the image is **not
secret**, because everyone can download the image.

If you need the console for a while, set both variables on the server container, and
remove them afterwards:

- `RELEASE_DISTRIBUTION=sname`
- `RELEASE_COOKIE`, a long random value of your own

The same variables exist on the agent, with the same risk.
