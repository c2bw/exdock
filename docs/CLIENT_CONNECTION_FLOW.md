# Agent connection

How a standalone agent connects to the server, step by step. This page does not
cover the connection between the browser and the server. In the code, the agent is
called the client.

## Overview

```mermaid
sequenceDiagram
  participant A as Agent
  participant S as Server
  A->>S: TLS handshake
  A->>S: HELLO (protocols, capabilities, credentials)
  Note over S: check release, token, name
  S->>A: ACCEPT
  S->>A: runtime_bundle
  Note over A: validate and load modules
  A->>S: ready
  Note over S: check digest, mark host online
  opt agent offers events.v1
    S->>A: docker_events: on or off
  end
  S->>A: command: node_refresh
  A->>S: result: containers and images
  loop while live updates are on
    A-->>S: docker_change
  end
  loop every 10 seconds
    A-->>S: heartbeat
  end
```

## Transport

The connection runs on the [`NodeWire`](https://hex.pm/packages/node_wire) library
over TLS. `NodeWire` owns framing, negotiation, heartbeats, limits, and reconnection.
Exdock defines the messages in `Exdock.Wire.V1` and the order in which they are
allowed in `Exdock.Wire.Phases`.

| Property | Value |
| --- | --- |
| Protocol | `exdock.agent`, version `1` |
| Payloads | Erlang external terms, decoded in safe mode and then validated |
| Capabilities | `jobs.v1` (required), `metrics.v1`, `events.v1`, `stats.v1`, `stacks.large.v1` |
| Largest message | 72 MiB, set in `Exdock.Wire.Limits` (16 MiB for agents without `stacks.large.v1`) |
| Simultaneous handshakes | 128 |
| Deadlines | TLS 5 seconds, authentication 10 seconds, `ready` 35 seconds |

By default, the server creates a self-signed certificate at startup. The agent does
not verify it: the connection is encrypted, but the agent cannot tell whether it
talks to the right server. The shared key only authenticates the agent to the
server. See the [accepted risk](UNVERIFIED_TLS_ACCEPTED_RISK_SPEC.md).

## Messages

`HELLO`, `ACCEPT`, `REJECT`, `CLOSE`, and heartbeats belong to `NodeWire`. These
belong to Exdock:

| ID | Message | Sent by | Phase |
| ---: | --- | --- | --- |
| 1 | `runtime_bundle` | Server | Initializing |
| 2 | `ready` | Agent | Initializing |
| 3 | `command` | Server | Ready |
| 4 | `progress` | Agent | Ready |
| 5 | `result` | Agent | Ready |
| 6 | `resource_sample` | Agent | Ready |
| 7 | `docker_events` | Server, only to agents with `events.v1` | Ready |
| 8 | `docker_change` | Agent, only after `docker_events` | Ready |

A message that is not allowed in the current phase closes the connection.

## Handshake

### 1. Agent startup

The agent reads its name, the server address, and the shared key from its
[configuration](CONFIGURATION.md#agent). It keeps only a hash of the key:

```elixir
:crypto.hash(:sha256, auth_key) |> Base.encode16()
```

### 2. Authentication

The agent sends these credentials with its `HELLO`:

```elixir
%{
  "agent_version" => "1.2.0",
  "auth_token" => "<uppercase SHA-256 Base16 token>",
  "node" => "<configured node name>"
}
```

The server checks that:

1. The node name is valid.
2. The agent release matches `~> 1.2.0`.
3. The token matches, using a constant-time comparison.
4. No connected agent already has that name.

The first three failures all reach the agent as `authentication_failed`. A name that
is in use is reported as `duplicate_identity`. The agent release and the protocol
version are independent.

### 3. `runtime_bundle`

Once authenticated, the server sends the BEAM modules required by the fixed
agent runtime:

```text
Exdock.AgentRuntime
Exdock.AgentRuntime.Executor
Exdock.AgentRuntime.Size
Exdock.AgentRuntime.Wire
```

The payload is:

```elixir
%{
  "version" => "1",
  "digest" => "<lowercase SHA-256 hex>",
  "modules" => [
    {ModuleName, beam_binary, filename},
    ...
  ]
}
```

The digest covers the module names and bytecode, but not filenames.

The client validates the complete digest and requires exactly the four modules
listed above, with no duplicates or additional modules. It loads each module
with `:code.load_binary/3` and starts `Exdock.AgentRuntime`.

This bundle updates only those four modules when the agent connects. The
executor calls `Exdock.ClientLib.Jobs`, whose Docker support code and image
mappers are compiled into the agent image. The connection and shared protocol
code are also packaged in that image. Updating the server does not replace
these dependencies. Pull and recreate every agent with the matching release,
or rebuild and recreate source-built agents, to receive changes such as image
inspection fixes. See the
[agent upgrade guide](../lib/exdock_client/README.md#deployment-and-upgrades).

### 4. `ready`

After the runtime starts, the client echoes:

```elixir
%{
  "bundle_version" => "1",
  "digest" => "<received bundle digest>",
  "metadata" => %{
    "platform" => "linux/amd64",
    "agent_version" => "1.2.0",
    "elixir_version" => "<Elixir version>",
    "otp_release" => "<OTP release>"
  }
}
```

The server requires an exact version and digest match and validates each
required metadata value as a bounded, non-empty string. Unknown metadata keys
are ignored. `ready` must arrive within 35 seconds after `ACCEPT`.

Only after `ready` is accepted does the server:

- mark the node online;
- publish node-up events;
- restore any persisted node state;
- attach the reported metadata to the connected node's in-memory state;
- ask the agent to follow Docker events, if it offers `events.v1`;
- enqueue a hidden live Docker refresh.

Agent metadata is live-only. It is removed when the node disconnects and is not
written to the database.

## Initial node refresh

The first normal command is:

```elixir
%{
  "id" => "<job id>",
  "kind" => "node_refresh",
  "args" => [
    %{"retrieve_resources" => false}
  ]
}
```

The agent queries its local Docker Engine in this order:

1. List and inspect containers.
2. If that succeeds, list and inspect images.

`retrieve_resources` is from older versions, where a refresh could also ask for
statistics. The server never does now, as they come with [metrics](#metrics).

The final refresh result is:

```elixir
%{
  "id" => "<same job id>",
  "kind" => "node_refresh",
  "node" => "<authenticated node name>",
  "data" => %{
    "containers" => %{
      "ok" => [
        %{
          "name" => "...",
          "id" => "...",
          "is_running" => true_or_false,
          "stack_name" => "... or nil",
          "image_tag" => "... or nil",
          "image_id" => "... or nil",
          "inspect" => docker_inspect_data,
          "resources" => nil
        }
      ],
      "errored" => [...]
    },
    "images" => %{
      "ok" => [
        %{
          "id" => "...",
          "name" => "...",
          "tags" => ["..."],
          "digest" => "...",
          "size" => integer,
          "shared_size" => integer,
          "build_date" => "<ISO-8601 timestamp>"
        }
      ],
      "errored" => [...]
    }
  },
  "error" => nil_or_error
}
```

The server verifies that the job ID was dispatched on this connection, the
command kind matches, and the payload's node matches the authenticated node
name before applying the snapshot.

When resource retrieval is enabled, each running container schedules three
samples roughly three seconds apart:

```elixir
%{
  "node" => "<node name>",
  "container_id" => "<container id>",
  "sample" => docker_container_stats
}
```

## Live Docker updates

With **Live Docker updates** turned on, the server sends `docker_events` when an
agent connects and whenever the setting changes:

```elixir
%{"enabled" => true}
```

The agent then follows the `/events` stream of its Docker Engine. It collects events
for half a second, or two seconds at most, inspects what they name, and answers with
`docker_change`:

```elixir
%{
  "node" => "<node name>",
  "status" => "live" | "change" | "resync" | "down",
  "changes" => nil_or_changes
}
```

| Status | Meaning | The server |
| --- | --- | --- |
| `live` | The stream is open | Refreshes the node once, for everything that happened before |
| `change` | `changes` has `containers`, `images`, `removed_containers`, and `removed_images` | Replaces only these, saves, and publishes |
| `resync` | More than 25 items changed, or one could not be inspected | Refreshes the whole node |
| `down` | The stream ended; the agent opens it again after 1 to 30 seconds | Shows this until the next `live` |

An inspection never overlaps a node refresh on the agent, so older data cannot
replace newer data. While a node is `live`, the server skips the refresh after a
container action. An agent without `events.v1` stays connected and works as before.

## Metrics

With **Metrics** turned on, the server sends `collect_stats` to agents that
offer `stats.v1`, when they connect and whenever the setting changes:

```elixir
%{"enabled" => true, "interval_seconds" => 10}
```

The agent then reads the Docker stats of all running containers at that interval and
sends each round as one `container_stats` message:

```elixir
%{
  "node" => "<node name>",
  "samples" => [%{"id" => container_id, "name" => container_name, "sample" => docker_container_stats}]
}
```

A sample has only the parts of the Docker response that the server uses. While
a round still runs, the next one is skipped, and a round is dropped when the connection
is busy. An agent without `stats.v1` stays connected and works as before.

## Steady-state commands

Every server command has this shape:

```elixir
%{
  "id" => "<job id>",
  "kind" => "<command kind>",
  "args" => [...]
}
```

Allowed command kinds are:

- `node_refresh`
- `container_recreate`
- `image_delete`
- `image_pull`
- `container_start`
- `container_stop`
- `container_restart`
- `container_logs`
- `container_resources`
- `stack_deploy`
- `stack_preview`
- `stack_remove`

Stacks with more than 12 MB of files are only sent to agents that offer
`stacks.large.v1`. For other agents the job fails with a message to update them.

Argument shapes are explicitly matched by the agent executor. The protocol does
not support arbitrary module/function RPC.

The client can send progress:

```elixir
%{
  "id" => job_id,
  "kind" => command_kind,
  "node" => node_name,
  "data" => progress_data
}
```

and a final result:

```elixir
%{
  "id" => job_id,
  "kind" => command_kind,
  "node" => node_name,
  "data" => result_data,
  "error" => nil_or_error
}
```

## Heartbeats, errors, and reconnection

The agent sends a heartbeat every ten seconds. The server closes a connection
without one for 30 seconds.

When a connection ends:

- the host is marked as down and its name becomes available again;
- jobs that were running on it fail with `:nodedown`;
- the agent tries to connect again within a second, then waits longer after each
  failed attempt, up to 20 seconds.

The agent never gives up, not even after a rejected login, a name that is in use, or
an incompatible protocol. Once the cause is corrected on the server, it connects by
itself. An agent that is busy when a new runtime bundle arrives closes the connection
and retries later, so running work can finish.

## Main files

| File | Purpose |
| --- | --- |
| `lib/exdock_client/exdock_protocol/lib/exdock/wire/` | Messages and phases |
| `lib/exdock_client/exdock_protocol/lib/exdock/protocol/` | Payloads, commands, runtime bundle, compatible versions |
| `lib/exdock/server/connection/supervisor.ex` | Starts the listener |
| `lib/exdock/server/connection/native/handler.ex` | Server side of a connection |
| `lib/exdock/server/connection/server.ex` | Sends commands, tracks which hosts are online |
| `lib/exdock_client/lib/application.ex` | Starts the agent |
| `lib/exdock_client/lib/connection/native/` | Agent side of a connection |
| `lib/exdock_client/lib/connection/runtime_installer.ex` | Loads the runtime bundle |
| `lib/exdock/agent_runtime/` | Runs commands on the agent |
