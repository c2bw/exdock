# Exdock protocol contract

This package defines what the server and the agent say to each other. Both Mix
projects include it as the local dependency `:exdock_protocol`. It lives in the
agent's folder so that the agent image can be built with it.

For the sequence of a connection, see
[Agent connection](../../../docs/CLIENT_CONNECTION_FLOW.md).

## Layers

1. **`NodeWire`**, a library, owns TLS framing, negotiation, heartbeats, limits, and
   reconnection.
2. **`Exdock.Wire.V1`** names the protocol and gives each message a numeric ID.
   **`Exdock.Wire.Phases`** says who may send which message, and when.
3. **`Exdock.Protocol.*`** describes and validates payloads: commands, results,
   snapshots, stacks, and the runtime bundle.
4. **The two handlers** connect this to the rest of the code:
   `Exdock.Server.Connection.Native.Handler` and
   `Exdock.Client.Connection.Native.Handler`.

Commands use a fixed list. A message never carries a server struct or a
`{module, function, args}` call. The only code that is ever sent is the runtime
bundle, which has exactly four allowed modules and a SHA-256 digest.

## Versions

| Version | Where | Change it when |
| --- | --- | --- |
| Protocol, `1` | `Exdock.Wire.V1` | A change breaks peers that worked before |
| Agent release and accepted range | `Exdock.Protocol.Compatibility` | The server needs something new from the agent |
| Runtime bundle | `Exdock.Protocol.Compatibility` | The format of the bundle changes |

They are independent. A new agent release does not replace a new protocol version.

`Exdock.Protocol.Contract` and the wire version `4` in `Compatibility` belong to the
framing used before `v0.2.0`. Nothing uses them for connections anymore, but their
tests still run. **Do not add new messages there.**

## Does my change need a new version?

**No**, if the bytes and the meaning of every accepted message stay the same. Examples
are refactoring, better logs, and stricter tests.

**Also no** for an optional field that old receivers ignore and new receivers can do
without. `repo_digests` in image snapshots is an example: without it, the receiver
uses `digest`.

**Yes**, if you change:

- the ID, shape, or meaning of an existing message;
- who may send a message, or in which phase;
- validation, so that messages accepted before are now rejected.

A new command that an old agent does not know needs at least a new agent release and
a new accepted range, so that the server refuses agents that cannot run it.

**Never reuse a message ID** for something else.

## Change the protocol

1. Change the message, phase, or payload in this package.
2. Validate it on the side that **receives** it. Never trust the other side.
3. Update both handlers in the same commit.
4. Update `Exdock.Protocol.Compatibility` if the agent has to be upgraded.
5. Test both directions, and test that malformed messages are rejected. Start with
   `test/exdock/server/connection/native/loopback_test.exs`, which connects the real
   handlers of both sides.
6. Update [Agent connection](../../../docs/CLIENT_CONNECTION_FLOW.md) and
   [the specification](../../../docs/PROJECT_SPEC.md#agent-protocol).
7. Run `mix precommit` and `mix test.release` from the root of the repository.

## Release a breaking change

The server accepts one protocol version, so the server and all agents are upgraded
together:

1. Build and publish both images from the same commit.
2. Upgrade the server. Agents of the old release are now rejected and stop trying.
3. Upgrade every agent right away.
4. Check that every host is back and completes a refresh.

Containers keep running in between, but Exdock cannot manage them. To go back,
restore the matching server, agents, and database.

`NodeWire` can offer several protocol versions at once. If a future change must not
interrupt anything, define `Exdock.Wire.V2` next to `V1`, support both for one
release, and remove `V1` later.
