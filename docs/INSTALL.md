# Install

Follow the [quick start](../README.md#quick-start) first. It installs the server
and one agent in a folder of your choice. This page covers everything after that.

The quick start stores the project name and the Compose file in `.env`, so plain
`docker compose` commands work inside that folder:

```sh
docker compose ps                         # is it running?
docker compose logs --tail=100 server client
docker compose stop                       # pause Exdock, your containers keep running
docker compose up -d                      # start it, or apply changes to .env
```

**Do not run `docker compose down -v`.** It deletes the database.

## Open the dashboard from another computer

The dashboard only listens on the host itself, at `127.0.0.1:4000`.

**For a quick look**, use an SSH tunnel and open
[http://localhost:4000](http://localhost:4000) on your computer:

```sh
ssh -L 4000:localhost:4000 you@your-server
```

**For regular use**, put a reverse proxy with HTTPS in front of it:

1. Set `PHX_HOST` in `.env` to the name in your address bar, for example
   `exdock.example.com`, and run `docker compose up -d`.
2. Let the proxy forward to `127.0.0.1:4000`, including WebSockets and the header
   `X-Forwarded-Proto: https`.
3. To limit login attempts by the visitor's address rather than the proxy's, set
   [`TRUSTED_PROXY_IPS`](CONFIGURATION.md#optional-server-settings) and let the
   proxy send the header `X-Forwarded-For`. Use the address that Exdock sees: for a
   proxy on the host itself, that is usually the gateway of the Docker network, for
   example `172.18.0.1`, not `127.0.0.1`.

## Add another Docker host

Each host runs its own agent. The agent connects to the server, so only the server
needs an open port.

### 1. Open the agent port on the server

Use an address on a private network or VPN, **never a public one**. See
[why](../SECURITY.md#agent-connections-require-a-trusted-path). Next to your
Compose file, create `compose.remote.yml`:

```yaml
services:
  server:
    ports:
      - "${AGENT_BIND_IP:?Set the server private/VPN IP}:5000:5000"
```

Change these lines in `.env`, then run `docker compose up -d`:

```dotenv
COMPOSE_FILE=compose.release.yml:compose.remote.yml
AGENT_BIND_IP=10.0.0.5
```

Allow port `5000` in the firewall for your agent hosts only.

### 2. Start the agent on the new host

Create a file named `.env.agent`. `AUTH_KEY` is the value from the server's `.env`:

```dotenv
NODE_NAME=docker-host-2
SERVER_HOST=10.0.0.5
SERVER_PORT=5000
AUTH_KEY=
```

Use the same release as the server:

```sh
chmod 600 .env.agent
docker run -d --name exdock-agent --restart unless-stopped \
  --label exdock.protected=true \
  --env-file .env.agent \
  -v /var/run/docker.sock:/var/run/docker.sock \
  -v /opt/exdock/stacks:/opt/exdock/stacks \
  ghcr.io/c2bw/exdock_client:v0.3.2
```

The host appears in the dashboard after a few seconds. If it does not, look at
`docker logs exdock-agent` and at [troubleshooting](TROUBLESHOOTING.md).

`NODE_NAME` must be unique. It may contain letters, digits, dots, dashes, and
underscores, and starts with a letter or digit. The name `local` is reserved.

## Build from source

This builds both images from the checked-out code and needs no published release:

```sh
git clone https://github.com/c2bw/exdock.git && cd exdock
```

Create `.env` as in the [quick start](../README.md#quick-start), with two changes:
set `COMPOSE_FILE=compose.quickstart.yml`, and leave out `EXDOCK_IMAGE_PREFIX` and
`EXDOCK_RELEASE_TAG`. Then:

```sh
docker compose up -d --build
```

Other hosts need an agent built from the same code. Build it from the root of the
repository, and use `exdock-agent:local` as the image in the command above:

```sh
docker build -f lib/exdock_client/Dockerfile -t exdock-agent:local .
```

## Good to know

- Exdock's own containers have the label `exdock.protected`, which prevents
  recreating them from the dashboard by accident. Add it to your own containers to
  protect them as well.
- The database is in the volume `exdock_exdock_data`. If you use a folder instead,
  the unprivileged user of the server must be able to write to it.
- The metrics history is in the volume `exdock_exdock_metrics`, about 10 MB for each
  container that ran for 30 days with the default settings. It stays empty until you turn on **Metrics**
  in the settings. It must be on a local disk. [Two settings](CONFIGURATION.md#common-server-settings)
  control how often containers are measured and how long the history is kept.
