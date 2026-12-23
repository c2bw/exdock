# Development

You need Elixir `1.20.2` and Erlang/OTP `29.0.4`, the versions CI uses, plus a C
toolchain for the native dependencies.

## Run it

```sh
mix setup
(cd lib/exdock_client/exdock_protocol && mix deps.get)
(cd lib/exdock_client_runtime && mix deps.get)
(cd lib/exdock_client && mix deps.get)
mix phx.server
```

Open [http://localhost:4000](http://localhost:4000) and sign in with
`admin@example.com` / `admin`. The database is `exdock_dev.db` in the project root.

There are no hosts yet. Start an agent in a second terminal. It connects to your
**real** local Docker, so the buttons in the dashboard act on your own containers:

```sh
cd lib/exdock_client
NODE_NAME=dev mix run --no-halt
```

## Check it

| Command | What it does | Needs Docker |
| --- | --- | --- |
| `mix test path/to/file_test.exs` | One test file, for quick feedback | No |
| `mix precommit` | Compiler warnings, Dialyzer, formatting, and all tests, including those of the agent. **Run it before every commit** | No |
| `mix test.docker` | The agent's Docker code against a disposable Docker Engine | Yes |
| `mix test.release` | Builds both images and tests server, agent, and Docker together | Yes |

See [Docker tests](../integration/docker/README.md) for the last two.

## Find your way

[AGENTS.md](../AGENTS.md#about-exdock) has a map of the code and the rules to
follow. It is written for coding agents, and people find it useful too. The
[project specification](PROJECT_SPEC.md) explains the design in depth.

| I want to change | Start in |
| --- | --- |
| A page | `lib/exdock_web/live/page_live/` |
| What a button does | `lib/exdock/operations.ex`, then `lib/exdock/runtime/command/` |
| Work that runs on a Docker host | `lib/exdock_client_runtime/lib/exdock/client_lib/` |
| Stacks from Git | `lib/exdock/gitops/` |
| Messages between server and agent | `lib/exdock_client/exdock_protocol/`, after reading its [README](../lib/exdock_client/exdock_protocol/README.md) |
