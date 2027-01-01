# Exdock Project Specification

This document describes the current backend and standalone-agent architecture.
It is the maintenance contract for command handling, state ownership,
persistence, events, jobs, and protocol compatibility.

## System boundaries

Exdock is a Phoenix application that manages Docker workloads on connected
nodes. The data flow is:

```text
LiveView -> Operations -> Runtime/Jobs -> Connections -> AgentRuntime -> Docker
         <- ReadModel/Events <- Persistence/Runtime <- result/progress -------
```

The public backend boundaries are:

- `Exdock.Operations` accepts every UI or automation command. Accepted commands
  return `{:ok, operation_id}`; validation failures return `{:error, reason}`.
- `Exdock.ReadModel` returns consistent page, node, settings, repository, and
  activity projections. UI code must not retrieve arbitrary server state.
- `Exdock.Events` publishes revisioned messages on stable cluster, settings,
  repositories, activity, and node topics.
- `Exdock.Runtime` validates commands and routes explicit commands, queries, and
  state mutations. It is the only application command gateway.

LiveViews may format browser values and maintain presentation state, but they do
not call storage modules, the job process, or the server state owner directly.

## Runtime and supervision

Backend processes use local OTP registration. `Exdock.Server.Supervisor` uses
`:rest_for_one` ordering so a failed dependency restarts its downstream
consumers without restarting healthy prerequisites. The supervised backend owns
the vault, broadcasts/events, activity, jobs, runtime state, notifications, and
connections.

`Exdock.Server` is the single authoritative in-memory state owner.
`Exdock.Runtime.Command`, `Exdock.Runtime.Query`, and
`Exdock.Runtime.Mutation` make its accepted interface explicit. There are no
parallel stores or dual writes.

Node identifiers are validated strings at connection, runtime, persistence,
job, protocol, and UI boundaries. Controlled atom inputs are normalized at a
small number of compatibility boundaries; no external or persisted node name is
converted into an atom.

## Commands and operations

An operation ID is created before accepted work is dispatched. The ID is
attached to resulting job details/packages and is included in activity events.
Operation lifecycle events distinguish acceptance from terminal completion.

Runtime commands form a finite vocabulary covering:

- cluster and node refresh;
- image pull, delete, and unused-image cleanup;
- container recreate, start, stop, restart, and logs;
- stack deploy, preview, and removal;
- registry and release refresh;
- user, node, image, container, repository, and imported settings changes;
- named automation workflows and activity cleanup.

State mutations use explicit domain/action values. Arbitrary callbacks and
storage-module `apply/3` dispatch are not command interfaces.

## State and persistence

SQLite remains the durable store. Server startup applies pending Ecto migrations
from `priv/repo/migrations`, including the migration that adds image repository
digests. Upgrades use the existing database rather than requiring a manual data
export and import. Back up the database and its matching `DB_VAULT_KEY` before
upgrading; rollback across schema changes requires the matching older images
and database backup. Container configuration remains encrypted by
`Exdock.Database.Vault` with the existing key contract.

Database modules are the schema adapters. `Exdock.Database.NodeName` owns node
validation and schema/runtime conversion without atom allocation. Cluster
snapshot reconciliation is pure until a persistence plan is built. The plan is
committed transactionally before the reconciled snapshot is published. A
failed transaction leaves the prior in-memory projection authoritative.
Settings, tag, container/image preference, and repository refresh mutations
follow the same persist-before-publish rule; batched writes roll back as one
unit.

Missing or corrupt records are handled at the adapter/reconciliation boundary;
they must not produce a partially published snapshot.

### Live Docker updates

Agents that offer the capability `events.v1` follow the events of their Docker
Engine while the cluster-wide setting is on. `Exdock.Server.State.LiveUpdates`
decides which agents do. These rules must hold:

- A change goes through the same reconciliation and transaction as a node refresh.
- The agent never inspects a change while a node refresh runs.
- Whenever events may have been missed, a full node refresh follows.
- A container that disappears and returns keeps its saved settings.
- Live updates never replace the refresh button, the refresh when an agent
  connects, or the periodic refresh of nodes with stacks from Git.

### Metrics

Agents that offer the capability `stats.v1` measure their running containers every
`METRICS_INTERVAL_SECONDS`, 10 by default, while the cluster-wide setting is on. `Exdock.Metrics.Store` keeps the points
in a TempoDB database next to SQLite for `METRICS_RETENTION_DAYS`, 30 by default.
These rules must hold:

- `Exdock.Metrics` lists the stored fields. A field never changes its name or type.
- Counters are stored as Docker reports them. Rates and totals are made when
  they are read.
- The state owner never waits for the metrics database.
- The numbers on the pages come from the same measurements, but from memory. A
  refresh of a node never asks for statistics.
- Charts read downsampled points. One query selects them for all IDs that a container
  had, so its cost hardly depends on how often the container was created again. Only if
  that is more than TempoDB reads at once, each group of fields has its own query.
- Exdock starts and runs without the metrics database. Points are then lost.
- Turning the setting off keeps what is stored until it expires.

## Stacks from Git

`Exdock.GitOps` owns everything that belongs to stacks from Git; the user guide is
`GITOPS.md`. `Sync` reads a repository into SQLite, `Decision` holds the pure rules
that compare the stored files with a node, and `Engine` is the only process that
starts stack operations. These rules must hold:

- Git is the only source of stack files. SQLite holds the last version read.
- No event other than a user's start or release may start a held container.
- Containers of a deployed stack are only replaced through Docker Compose.
  `GitOps.Managed` tells the rest of the server which containers these are.
- The agent refuses to deploy over containers that Exdock never deployed, unless
  the user approved the takeover. The server's view of a node can be outdated, so
  the agent makes the final check.
- The agent only replaces or deletes files it recorded as coming from Git. A new
  file from Git never replaces a different local file, not even after a takeover.
- A deviation is repaired only after a second report of the node confirms it.
- Removing a stack never removes volumes. A repository that cannot be read, or a
  stack that is invalid, never counts as deleted.
- Decrypted files exist in the memory of the server and on the node only. The
  `Exdock.Sensitive` wrapper keeps them out of logs and crash reports.

## Jobs, activity, and automation

Jobs are represented by explicit details, specs, targets, packages,
dependencies, and terminal results. The dispatcher preserves:

- local and remote execution;
- deduplication and linking;
- dependency and package completion;
- progress updates and activity projection;
- local task monitoring and crash conversion;
- node-disconnection failure cleanup;
- follow-up refreshes after Docker mutations.

The jobs process owns multi-node completion and retains each unfinished node's
disconnect index until that node responds. It accumulates failures and emits
one terminal result after all targets settle. Refresh updates complete jobs
without depending on the logging consumer; restarting logging cannot block a
workflow continuation.

Multi-spec details dispatch each execution under its generated sub-ID. The
parent detail remains pending until every execution settles, retaining the first
failure. Dependencies, packages, workflow continuations, and the parent terminal
event resolve once at that aggregate boundary.

Container recreation preserves existing anonymous volume identities and accepts
locally available image digests. Auto-removing containers are rejected before
any destructive operation. Adapter exceptions and exits enter the same
compensation path as returned errors, restoring the original container when a
replacement step fails.

Docker copies the defaults of an image into each container. Recreation compares the
container with the image it was created from and only requests what differs, so the
replacement gets the defaults of its own image. If the old image is gone, all
settings are kept and the agent logs a warning. A container that Docker is
restarting counts as running. For a container in the network of another one, the
host name and exposed ports are left out, because Docker refuses them.

The agent seals each command before it keeps it: an inspected message, state, or stack
trace only shows its ID and kind. When a stack command crashes, the log and the result
name the kind of exception but not its message, which could quote a file.

Agents send errors as text. The server decodes messages in safe mode and closes the
connection when a message has an atom that it does not know.

Refresh failures use protocol-valid empty result sets so terminal errors cannot
crash command dispatch. Partial snapshots retain known containers and images
whose inspections failed, while confirmed absences still synchronize deletion
markers. Partial failures stop required workflow continuations. Refreshes carry
server-generated dispatch generations; late or duplicate generations complete
without replacing a newer committed node snapshot.

Recreation protection matches Exdock names without case sensitivity and also
honors the Docker label `exdock.protected=true`. Both Compose examples set this
label, and the server and container-manager controls use the same policy.
Resource sampling discards history before a cumulative-counter reset and derives
throughput only from the current sample window.

Dispatch failure terminates the exact failed socket owner before releasing its
node name. Client messages carry their originating handler PID and the state
owner checks current registry ownership before applying them, including messages
queued before a connection was replaced.

A saved-snapshot hydration failure leaves a minimal connected node with its
metadata and saved node settings so a live refresh can repair the cache.
Workflow plans retain their automation flag across individual details and bulk
packages. Registry tag updates reject older observation timestamps before cache
mutation, database writes, or notifications; newer observations may still report
an intentional rollback to an older image.

`Exdock.Server.Jobs.State` is a pure reducer. It returns dispatch, monitoring,
package, and continuation effects to the owning `Exdock.Server.Jobs` process,
which alone starts tasks, communicates with nodes, and publishes lifecycle
events.

Automation uses named workflow continuations instead of callback composition.
The standard workflow performs registry refresh, node refresh, container
updates, and release fetching according to settings. A failed required step
stops downstream work.

`Exdock.Events` is the lifecycle source for UI activity and operation
completion. Notification delivery is a consumer of lifecycle events rather than
a state owner.

## Agent protocol

The standalone agent and the server share `lib/exdock_client/exdock_protocol`. The
connection runs on `NodeWire` over TLS, with the protocol `Exdock.Wire.V1` (ID
`exdock.agent`, version `1`, required capability `jobs.v1`). `NodeWire` owns framing,
negotiation, authentication deadlines, heartbeats, limits, and reconnection.
[CLIENT_CONNECTION_FLOW.md](CLIENT_CONNECTION_FLOW.md) describes the sequence.

Terms are decoded with Erlang safe decoding and then validated by the receiving
endpoint. The agent loads libraries on first use to save memory, so
`ExdockClient.ModulePreloader` loads its own modules, and with them the atoms of
the protocol, before it connects. `Exdock.Wire.Phases` defines which message each side may send in which
phase. Application messages are explicit maps for:

- `runtime_bundle`
- `ready`
- `command`
- `progress`
- `result`
- `resource_sample`
- `docker_events`
- `docker_change`

The command allowlist is node refresh, container recreate/start/stop/restart/
logs/resource sampling, image pull/delete, and stack deploy/preview/remove. A message cannot choose an
arbitrary module or function. The client invokes the fixed
`Exdock.AgentRuntime` entrypoint and `Exdock.AgentRuntime.Executor` matches each
command shape explicitly.

Runtime bundles are versioned and carry an aggregate SHA-256 digest. The client
validates the digest and module allowlist before loading any BEAM. A `ready`
message must echo the accepted bundle version and digest before the server marks
the connection initialized. It also reports bounded, validated metadata for the
agent platform, agent version, Elixir version, and OTP release. This metadata is
kept only for the lifetime of the connected node and is not persisted.

An incompatible protocol, agent release, or authentication token is rejected on every
attempt. The agent keeps trying, at most 20 seconds apart, until the cause is corrected.

The runtime bundle contains exactly `Exdock.AgentRuntime`,
`Exdock.AgentRuntime.Executor`, `Exdock.AgentRuntime.Size`, and
`Exdock.AgentRuntime.Wire`. The executor delegates Docker work to
`Exdock.ClientLib.Jobs`. Those jobs, image mappers, Docker adapters, shared
protocol code, and connection support are packaged in the agent image and are
not replaced by a runtime bundle. Deploy the matching agent image to every node
when upgrading; a server-only deployment cannot deliver changes to that support
code, even when the wire and agent compatibility versions stay the same.

## Connection lifecycle and ownership

The connection handler validates release version, authentication, node name,
duplicate ownership, bundle readiness, and heartbeat state. The TCP server owns
the node-to-handler routing table. A result or progress message is accepted only
from the handler authenticated for that node; spoofed ownership is rejected.

Disconnecting a node removes connection ownership and fails every active remote
job indexed for that node. A replacement connection cannot silently take over a
live name.

The cluster state only holds connected nodes. `State.OfflineNodes` keeps the names
of the other known nodes, which are all saved nodes after a start, and the
dashboard shows them. Forgetting an offline node deletes its row in `nodes` and
keeps its settings.

Connection-tree startup clears the authoritative online-node projection through
the normal disconnect lifecycle before accepting new clients. If only a part of
the NodeWire server fails, NodeWire reports every connection lost with it, and each
node takes the same path. Both fail the pending remote jobs of these nodes. Agents
may then reconnect and establish fresh ownership.

Registry refresh completion commits partial metadata before publishing its
terminal result. Any failed request or worker exit marks the job failed. Workflow
continuations go on if at least one image could be checked and no worker exited, so
one image that cannot be checked does not stop the updates of all others. A failed
check never replaces the digest and date of an earlier successful one.

A settings import overwrites the entries in the text and keeps everything else,
because an export only covers what the server had loaded, without offline hosts.

## UI contract

Routes, controls, settings, status outcomes, and Docker workflows remain
compatible with the pre-rewrite application. UI implementation may consume new
events or projections, but observable workflow outcomes are the compatibility
boundary. Phoenix authentication, login throttling, account persistence, and
telemetry remain unchanged.

## Verification and release procedure

Remote registry metadata is resolved in-process through the `regc` library.
Production releases therefore do not require a separate registry-client
executable.

Before release:

1. Run `mix precommit` in the repository root. This also verifies and tests the
   standalone client and client runtime.
2. Run `mix test.release` on an isolated test host for each deployed Docker Engine
   version. It builds both production images and checks the server-to-agent
   command path against disposable real Docker resources, including update and
   rollback. `scripts/check-release.sh` runs both gates; `mix test.docker` provides
   the smaller production-adapter suite. See `integration/docker/README.md`.
3. Build server and client releases from the same commit.
4. Start the Docker-backed environment and verify authentication and bundle
   readiness for every node.
5. Exercise refresh, image pull/delete, container lifecycle/logs/resources,
   registry/release fetching, settings import, and scheduled automation.
6. Restore a backup into a separate volume, start the matching server/agent
   pair, and verify that pending migrations apply and existing data remains
   readable with the matching vault key. See `docs/BACKUP_RESTORE.md`.

For a protocol upgrade, publish both images first, deploy the server, and then
immediately deploy every client. Old peers are intentionally rejected. Rollback
must restore a matching server/client pair. See
`lib/exdock_client/exdock_protocol/README.md` for the protocol checklist.

## Change rules

- Add UI actions through `Operations`, reads through `ReadModel`, and observable
  lifecycle changes through `Events`.
- Keep one authoritative state owner and one persistence write path.
- Do not allocate atoms from node names or other external identifiers.
- Do not add arbitrary RPC, serialized server jobs, or module/function command
  payloads to the agent protocol.
- Preserve the SQLite schema and vault format unless a separately planned,
  tested migration is explicitly required.
- Add characterization tests before changing an existing workflow and keep the
  root precommit pipeline green at every deployable stage.
