<div align="center">

<img src="priv/static/images/exdock.svg" alt="" width="96">

# Exdock

**All your Docker hosts on one screen.**<br>
Deploy from Git, see what is outdated, and update on your schedule, without SSH.

[![Release](https://img.shields.io/github/v/release/c2bw/exdock?color=0d9488)](https://github.com/c2bw/exdock/releases/latest)
[![Tests](https://github.com/c2bw/exdock/actions/workflows/docker-commands.yml/badge.svg?branch=main)](https://github.com/c2bw/exdock/actions/workflows/docker-commands.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-0d9488)](LICENSE)

[Quick start](#quick-start) · [Features](#features) · [Documentation](docs/README.md) · [Security](SECURITY.md)

![The Exdock dashboard: ten containers on two hosts, two of them with an update available](docs/images/dashboard.png)

</div>

Exdock is a self-hosted dashboard for people who run containers on more than one
machine. A server shows everything in your browser. A small agent on each host
does the work. Updates to the page arrive live, so there is nothing to reload.

## Features

- **Every host at a glance.** See what runs, what stopped, and what has a newer
  image, with CPU, memory, disk, and network use.
- **Stacks from Git.** Push a Compose file and Exdock deploys it, keeps it that
  way, and restores what was changed by hand. Works with GitHub, GitLab, and any
  Git server, and reads secrets encrypted with SOPS.
  [Read more](docs/GITOPS.md)
- **Updates on your terms.** Update one container with a click, or let a schedule
  do it. Priorities decide which containers may update on their own.
- **Safe recreation.** If a replacement container does not start or becomes
  unhealthy, Exdock puts the original back.
- **Everyday tools.** Start, stop, restart, read logs, clean up images, and follow
  the release notes of the projects you run.

> [!NOTE]
> Stacks from Git comes with the next release. It is not in `v0.2.0`. To try it
> now, [build from source](docs/INSTALL.md#build-from-source).

<details>
<summary><b>More screenshots</b></summary>

**Stacks from Git**

![Three stacks deployed from a Git repository to two hosts](docs/images/stacks.png)

**Containers of one host**

![Containers of one host, grouped into outdated and up to date](docs/images/containers.png)

**Automation**

![Automation page with the update schedule and a policy for each container](docs/images/automation.png)

</details>

## Quick start

You need a Linux host (amd64) with Docker Engine, Docker Compose v2, and OpenSSL.
This installs the server and an agent for the same host, with fresh secrets:

```sh
mkdir exdock && cd exdock
curl -fsSLO https://github.com/c2bw/exdock/releases/download/v0.2.0/compose.release.yml

(umask 077; set -o noclobber; cat > .env <<EOF
COMPOSE_PROJECT_NAME=exdock
COMPOSE_FILE=compose.release.yml
EXDOCK_IMAGE_PREFIX=ghcr.io/c2bw/exdock
EXDOCK_RELEASE_TAG=v0.2.0
NODE_NAME=docker-host-1
UI_EMAIL=admin@example.com
UI_PASSWORD=$(openssl rand -hex 12)
SECRET_KEY_BASE=$(openssl rand -hex 64)
DB_VAULT_KEY=$(openssl rand -base64 32)
AUTH_KEY=$(openssl rand -hex 32)
EOF
)

docker compose up -d
grep '^UI_' .env
```

Open [http://localhost:4000](http://localhost:4000) and sign in with the email and
password that the last command printed. Your host appears within about half a
minute.

**Keep `.env` safe.** It holds your secrets, and without its `DB_VAULT_KEY` a
backup of the database cannot be read.

Next: [open it from another computer](docs/INSTALL.md#open-the-dashboard-from-another-computer)
or [add another host](docs/INSTALL.md#add-another-docker-host).

## How it works

```mermaid
flowchart LR
  B([Browser]) <--> S[Exdock server]
  G[(Git)] -.-> S
  R[(Image registries)] -.-> S
  S <-- TLS --> A1[Agent on host 1] --> E1[Docker]
  S <-- TLS --> A2[Agent on host 2] --> E2[Docker]
```

Agents connect to the server, so your Docker hosts need no open port. They accept
a fixed list of commands and cannot be asked to run anything else. If the server
is down, your containers keep running.

## Before you expose it

Whoever controls Exdock controls Docker on every connected host.

- **Keep the agent port on a private network or VPN.** The connection is encrypted,
  but agents do not verify the identity of the server.
- **Put HTTPS in front of the dashboard** before you open it to a network.
- **There is one administrator account**, with no roles or read-only users.

[SECURITY.md](SECURITY.md) explains the details and how to report a vulnerability.

## Documentation

| I want to | Read |
| --- | --- |
| Install, use a domain, add hosts | [Install](docs/INSTALL.md) |
| Deploy stacks from Git, or move from Portainer | [Stacks from Git](docs/GITOPS.md) |
| Look up a setting | [Configuration](docs/CONFIGURATION.md) |
| Upgrade | [Upgrade](docs/UPGRADING.md) |
| Back up and restore | [Backup and recovery](docs/BACKUP_RESTORE.md) |
| Fix a problem | [Troubleshooting](docs/TROUBLESHOOTING.md) |
| Work on Exdock | [Development](docs/DEVELOPMENT.md) |

Using an AI assistant? Point it to [llms.txt](llms.txt). Coding agents start with
[AGENTS.md](AGENTS.md).

## License

[MIT](LICENSE). Built with [Elixir](https://elixir-lang.org) and
[Phoenix LiveView](https://github.com/phoenixframework/phoenix_live_view).
