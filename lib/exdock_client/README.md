# Exdock agent

The agent runs on every Docker host and connects to the Exdock server. To install
one, see [add another Docker host](../../docs/INSTALL.md#add-another-docker-host).
This page is the reference. In the code, the agent is called the client.

The client connects to the Exdock server over SSL, authenticates with the shared
`AUTH_KEY`, validates and loads a SHA-256-protected runtime bundle, and executes
only validated NodeWire commands through the fixed `Exdock.AgentRuntime` entrypoint.
The server cannot request arbitrary module/function execution.

## Configuration

Runtime configuration is read from environment variables:

| Variable | Default | Description |
| --- | --- | --- |
| `NODE_NAME` | `example_name` | Unique client node name shown by the server. |
| `SERVER_HOST` | `localhost` | Exdock server host. |
| `SERVER_PORT` | `5000` | Exdock server TCP port. |
| `AUTH_KEY` | Required in production | Shared secret used to authenticate the client. |
| `STACKS_DIR` | `/opt/exdock/stacks` | Folder for the files of stacks deployed from Git. |
| `RECREATE_READINESS_TIMEOUT_MS` | `30000` | How long a recreated container may take to become ready. A slower health check gets the time it needs. `0` turns the check off. |
| `ERL_FLAGS` | None | Options for the Erlang VM. They override the defaults in `rel/vm.args.eex`, for example `+S 4:4 +SDcpu 4:4 +SDio 4` for four threads instead of two. |

Both the server and client hash `AUTH_KEY` with SHA-256 before comparing it.
Production releases refuse to start when `AUTH_KEY` is missing or empty. Use a
unique, randomly generated value and configure the same value on the server and
every client.

`NODE_NAME` must be unique per connected client. It can be up to 64 characters
long, must start with a letter or number, and may contain only letters, numbers,
underscores, dots, and dashes. The reserved name `local` is not allowed.

Valid example names:

```text
nas-01
docker_host_1
node-01.eu_west
```

Invalid example names:

```text
local
my node
_node
node@host
host:5000
```

## Memory

The release loads modules on first use (`RELEASE_MODE=interactive`) and starts two
threads of each kind, whatever the number of CPUs. The generated Docker API client
alone has more than 500 modules, and an agent uses few of them.

Messages from the server are decoded in safe mode, which refuses unknown atoms.
`ExdockClient.ModulePreloader` therefore loads the agent's own modules before the
agent connects. An atom in a message from the server must appear in one of these
modules; `test/module_preloader_test.exs` checks every message in a fresh VM.

A stack from Git arrives as one message, so the agent briefly needs about three times
the size of the stack while it receives one. `Exdock.ClientLib.Memory` gives that memory
back once the files are written, before Docker Compose runs. The previous files wait
in `.exdock/<project>.undo` inside the stacks folder, in case the deployment is undone.

## Stacks from Git

The agent image contains Docker Compose. To deploy stacks from Git, mount the
stacks folder at the same path on the host and in the container:

```yaml
volumes:
  - /var/run/docker.sock:/var/run/docker.sock
  - /opt/exdock/stacks:/opt/exdock/stacks
```

Docker resolves a relative mount such as `./config.yml` on the host, so the two
paths must be identical. Without the mount, the agent refuses to deploy. It
closes the folder to other users of the host because it can hold decrypted
secrets.

Only files that came from Git are changed or deleted. Data that a container
writes next to its Compose file is kept, and removing a stack keeps its volumes.

To pull from a private registry, mount a Docker `config.json` that contains the
credentials at `/home/nonroot/.docker/config.json`.

## TLS And Trust

The server generates a fresh self-signed certificate at startup. The agent
accepts that certificate with `verify: :verify_none` and requires no CA file.
An optional server certificate and key can be supplied through
`NODEWIRE_CERT_FILE` and `NODEWIRE_KEY_FILE`.

TLS encrypts the connection. Deploy agents on a trusted private network or
authenticated VPN that establishes the server's identity. The shared
`AUTH_KEY` authenticates the agent to the server. The deployment assumptions
are documented in the
[unverified TLS accepted-risk specification](../../docs/UNVERIFIED_TLS_ACCEPTED_RISK_SPEC.md).

## Development

Wire format, compatibility, and upgrade procedures are documented in the
[shared protocol contract README](exdock_protocol/README.md).

For a focused client-only check, run the nested pipeline from this directory:

```sh
mix precommit
```

Before committing or deploying, run the authoritative pipeline from the
repository root. It includes the client and client-runtime checks:

```sh
cd ../..
mix precommit
```

## Deployment and upgrades

Server and client releases must be built from a compatible commit and upgraded
together. Agents of an incompatible release are rejected until they are upgraded, so
this is not a rolling upgrade. See the [upgrade guide](../../docs/UPGRADING.md) for
the steps on a normal installation.

1. Build and publish both release images.
2. Deploy the server.
3. Immediately deploy every client node.
4. Verify that each node authenticates, accepts the runtime bundle, sends
   `ready`, and completes a refresh.

Docker workloads continue running while an agent is disconnected, but Exdock
cannot manage that node. Rollback requires restoring a matching server/client
pair.

Updating only the server does not update the full agent. On connection, the
server delivers exactly four modules:

- `Exdock.AgentRuntime`
- `Exdock.AgentRuntime.Executor`
- `Exdock.AgentRuntime.Size`
- `Exdock.AgentRuntime.Wire`

The executor delegates Docker work to `Exdock.ClientLib.Jobs`. Jobs, image
mappers, Docker adapters, connection handling, and shared protocol code remain
the versions packaged in the agent image. For example, fixes to dangling-image
inspection require replacing that image even if the runtime bundle has updated
successfully and the compatibility versions have not changed.

For the standalone Compose example, select the matching image release and run
these commands on each agent host using its existing configuration:

```sh
docker compose pull client
docker compose up -d client
```

For source deployments, rebuild and recreate each agent. Build the client image
from the repository root so its packaged support code is included:

```sh
docker build -f lib/exdock_client/Dockerfile .
```
