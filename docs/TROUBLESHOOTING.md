# Troubleshooting

Start with the logs. Run this in your installation folder:

```sh
docker compose ps
docker compose logs --tail=100 server client
```

## Installing

| Symptom | What to check |
| --- | --- |
| Compose says a variable is missing | Fill it in `.env`. `docker compose config --quiet` tells you whether everything is set. |
| An image cannot be pulled | Does `EXDOCK_RELEASE_TAG` name a [published release](https://github.com/c2bw/exdock/releases)? |
| The server keeps restarting | The log names the reason: a missing variable, an invalid `DB_VAULT_KEY`, or a database folder it cannot write to. |

## Signing in

| Symptom | What to check |
| --- | --- |
| The page does not open | The dashboard only listens on the host itself. See [how to reach it from another computer](INSTALL.md#open-the-dashboard-from-another-computer). |
| The page keeps reconnecting behind a proxy | `PHX_HOST` must match the address bar, and the proxy must forward WebSockets and `X-Forwarded-Proto: https`. |
| The password is rejected | Use the values from `.env`. After a change, run `docker compose up -d`; `restart` does not read the file again. |

## Hosts and agents

| Symptom | What to check |
| --- | --- |
| A host does not appear | Read the agent's log. Check `AUTH_KEY`, that `NODE_NAME` is unique, and that the agent can reach `SERVER_HOST`. |
| `SERVER_HOST=localhost` does not work | Inside a container, `localhost` is the container itself. Use the address of the server. |
| `authentication_failed` although the key is right | The agent may have an incompatible release or an [invalid name](INSTALL.md#2-start-the-agent-on-the-new-host). Use [the same release](UPGRADING.md) for the server and all agents. |
| `duplicate_identity` | Another agent with this `NODE_NAME` is connected. Give each host its own name. The agent keeps trying, because this also happens for a short time after a lost connection. |
| The agent stopped trying | Agents up to 0.3.1 do not retry after a rejected login or an incompatible version. Correct the cause and restart the agent. Newer agents keep trying. |
| A host shows "Offline" | Its agent is not connected. Check that the host and the agent run and that the agent can reach `SERVER_HOST`. If you no longer use the host, press **Forget**. It appears again if its agent connects, with its settings. |
| A host shows "No live updates" | Its agent is too old. [Upgrade it](UPGRADING.md). Until then, use the refresh button. |
| The Metrics tab stays empty | Turn on **Metrics** in the settings and wait for two measurements, 20 seconds by default. If the tab says that the agent is too old, [upgrade it](UPGRADING.md). If the server log says "Container metrics cannot be stored", the server cannot write to `/metrics`, or it is a network file system. |
| A host shows "Live updates interrupted" | The agent lost the event stream of Docker and opens it again by itself. If this stays, read the agent's log and check that Docker runs. |
| The agent cannot use Docker | Mount `/var/run/docker.sock`. The agent grants its user access to the socket by itself. |

## Containers and data

| Symptom | What to check |
| --- | --- |
| Recreating a container fails its readiness check | The original was restored. Look at the log and health check of the container. If it only starts slowly, give the health check a longer start period, or raise [`RECREATE_READINESS_TIMEOUT_MS`](CONFIGURATION.md#agent). |
| An updated container still has old variables, labels, or an old command | Exdock up to 0.3.2 kept the defaults of the old image. Update the agent, then create the container once more with your Compose file or `docker run` command. |
| Settings cannot be read after a restore | The `DB_VAULT_KEY` does not belong to this database. Use the one from the same backup. |
| A stack from Git is not deployed | See [problems with stacks](GITOPS.md#problems). |

## Report a problem

[Open an issue](https://github.com/c2bw/exdock/issues) with your Exdock release,
your Docker version, what you did, and the relevant part of the logs. **Remove
passwords, tokens, and private addresses first.** Report security problems
[privately](../SECURITY.md#report-a-vulnerability-privately).
