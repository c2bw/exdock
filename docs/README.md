# Exdock documentation

New here? Start with the [quick start](../README.md#quick-start).

## Use Exdock

| Page | What it covers |
| --- | --- |
| [Install](INSTALL.md) | Remote access, HTTPS, more Docker hosts, building from source |
| [Stacks from Git](GITOPS.md) | Deploying Compose stacks from a repository, secrets, moving from Portainer |
| [Configuration](CONFIGURATION.md) | Every environment variable of the server and the agent |
| [Upgrade](UPGRADING.md) | Moving the server and agents to a new release |
| [Backup and recovery](BACKUP_RESTORE.md) | Saving the database and its key, and testing a restore |
| [Troubleshooting](TROUBLESHOOTING.md) | Symptoms and what to check |
| [Security](../SECURITY.md) | What Exdock protects, what it does not, and how to report a problem |

## Work on Exdock

| Page | What it covers |
| --- | --- |
| [Development](DEVELOPMENT.md) | Setup, running the server and an agent, checks |
| [Project specification](PROJECT_SPEC.md) | Architecture and the rules that must hold |
| [Agent connection](CLIENT_CONNECTION_FLOW.md) | How an agent connects, step by step |
| [Agent](../lib/exdock_client/README.md) | The standalone agent and its release |
| [Protocol contract](../lib/exdock_client/exdock_protocol/README.md) | Messages, versions, and how to change them |
| [Docker tests](../integration/docker/README.md) | Tests against a real, disposable Docker Engine |
| [Accepted TLS risk](UNVERIFIED_TLS_ACCEPTED_RISK_SPEC.md) | Why agents do not verify the server certificate |

## Maintain the project

| Page | What it covers |
| --- | --- |
| [Releases](RELEASING.md) | Preparing, publishing, and verifying a release |
| [GitHub maintenance](GITHUB_MAINTENANCE.md) | Repository settings, CI caches, and action pins |
