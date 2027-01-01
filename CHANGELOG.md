# Changelog

Entries describe releases by tag. A release is available only after its GitHub
publication workflow succeeds. The historical `v0.0.1` tag predates this release
pipeline; coordinated public image releases begin with `v0.1.1`.

## [0.3.3]

Closes a serious security hole in the server, uses much less memory, and fixes many problems with updates and stacks from Git.
**Update soon**, above all if the server uses `network_mode: "host"` or shares a Docker network with other containers.

### Security

- The server no longer accepts remote Erlang connections. Before, everyone who could reach the server container's own network address, such as another container on the same Docker network or a local user of the host, could take control of the server and with it of all connected hosts. The normal Compose files did not publish the ports to other machines, but `network_mode: "host"` did. Until you update, set `RELEASE_DISTRIBUTION=none` in the environment of the server container and create it again. If someone else may have had such access, also replace `AUTH_KEY` and the other secrets of the server. `bin/exdock rpc` and `bin/exdock remote` no longer work unless you [turn this on](https://github.com/c2bw/exdock/blob/v0.3.3/docs/CONFIGURATION.md#remote-erlang-console).

### Changed

- The server uses much less memory. It now loads only the code it needs and starts four threads of each kind instead of one for every CPU; `ERL_FLAGS` changes the number of threads.
- Agents use much less memory, roughly half as much on a host with many CPU cores. They now load only the code they need and start two threads instead of one for every CPU. Update the agents to benefit from this; `ERL_FLAGS` changes the number of threads.
- Agents release the memory of a large stack from Git as soon as its files are written, instead of keeping it during the deployment and long after it. Replaced files are kept on disk until the deployment is decided, no longer in memory.
- A stack from Git can now hold up to 64 MB of files instead of 12 MB. Update the agents too: an older agent still accepts only 12 MB, and Exdock tells you when a stack needs a newer one.
- Updated the library for agent connections (NodeWire 0.2.3). When an agent or the server stops, messages sent just before are no longer lost, and the server log says that the agent was stopped instead of only that the connection closed.
- Updated the library for metrics (TempoDB 0.2.2). Metrics are read and saved faster, above all with many containers or a long history.
- Long timeframes in the **Metrics** tab load several times faster for containers that were created again many times, for example by updates. The charts look the same.

### Fixed

- A commit that adds a file to a stack no longer overwrites a file that already exists at that place on the node, for example one written by a container. The deployment now fails with a message that names the file, and nothing is changed. Update the agents to get this fix.
- A node that goes offline no longer disappears from the dashboard. It stays there with the time it was last seen, and the headline says that it is offline instead of "Everything is up to date". This also works after a restart of the server. For a node you no longer use, press **Forget**.
- A Git access token can no longer end up in the server log when the **Stacks** page has to wait too long, or when the disk is full.
- Saving the access of a repository without typing a token no longer deletes the stored token, and saving a new token no longer deletes the username. To delete a token, tick **Remove the saved token**.
- A full disk or a locked database no longer restarts the server's core and disconnects all agents. The change that could not be saved is reported as failed, and Exdock goes on once it can save again.
- The Mass Container Manager now follows changes while it is open. Before, it kept showing containers that were already updated, and a second click updated them again.
- `TRUSTED_PROXY_IPS` now works for proxies with an IPv4 address. Before, it was ignored for them, so all visitors shared one login limit, and anyone could lock you out of the login page.
- Disconnecting a repository, reading a repository, and other changes no longer fail now and then with "Database busy" when Exdock saves something else at the same moment.
- Reverting a commit whose deployment failed now deploys the earlier version of the stack again. Before, Exdock showed the stack as in sync, although files and containers of the failed version could still be on the host. If a stack is in this state from before the update, press **Deploy again** on its page once.
- Replacing the folder of a stack in Git with a symbolic link or a submodule no longer removes the running stack. It keeps running, and the **Stacks** page shows the problem.
- Importing settings no longer deletes settings that are missing from the text. Before, it removed those of every host that was offline during the export, and of every section left out. Now an import changes only what the text contains.
- An update is no longer undone because the health check of the new image is slow. Exdock gave up after 30 seconds, but with Docker's default settings the first health check only runs after 30 seconds, so such containers could never be updated. Exdock now waits as long as Docker needs to decide. Update the agents to get this fix.
- One image that cannot be checked, for example one you built yourself, no longer stops the automatic updates of all other containers. Exdock still reports the image that failed.
- When a registry cannot be reached, Exdock keeps what it already knew about an image. Before, containers lost their "outdated" mark, and the next successful check reported a new image when there was none.
- Updating a container now uses the command, variables, labels, and other defaults of the new image. Before, it kept those of the old image, so an update could run new software with old settings. Your own settings are kept, except for one that has exactly the value of the old image's default: it follows the new image. Containers that Exdock updated before still carry old defaults, because Docker does not tell them apart from your settings. Create such a container once more with your Compose file or `docker run` command to get rid of them. Stacks from Git were not affected.
- Updating or recreating a container in a crash loop now starts the new container. Before, it stayed stopped, and Exdock reported success.
- Containers that use the network of another container, for example of a VPN, can now be updated and recreated.
- An agent no longer loses its connection when a command fails with an error that the server does not know.
- An agent no longer writes the decrypted files of a stack from Git to its log, or sends parts of them to the server, when it fails unexpectedly while it handles the stack.
- Container logs show colors and text styles correctly, also bold colors, the 256-color palette, and RGB colors. Before, some codes stayed visible or changed the look of the text after them.
- Fetching container logs no longer fails when a container prints bytes that are not valid text.

### Compatibility and migration

- Server and agent package versions: `0.3.3` from the same source revision.
- Shared runtime/protocol package versions: `0.4.0`.
- Agent compatibility version: `1.2.0`; server accepts `~> 1.2.0`. Agents of `v0.3.2` stay connected, but the fixes for container updates, for files of stacks, and for the agent's log, the lower memory use of agents, and stacks of more than 12 MB need the new agent image.
- Startup applies a new database migration. [Back up the database](https://github.com/c2bw/exdock/blob/v0.3.3/docs/BACKUP_RESTORE.md) and `DB_VAULT_KEY` before you upgrade.
- **`bin/exdock rpc` and `bin/exdock remote` no longer work by default.** If you use them, [turn them on](https://github.com/c2bw/exdock/blob/v0.3.3/docs/CONFIGURATION.md#remote-erlang-console) first.

## [0.3.2]

Agents reconnect faster and never give up, and metrics charts are faster and more accurate.

### Changed

- Updated the libraries for agent connections (NodeWire 0.1.3), metrics (TempoDB 0.2.0), and Loki notifications (Glasgow 0.2.5).
- Updated the libraries that show release notes (MDEx 0.16.1) and fetch data over HTTP (Mint 1.12.2). The Mint update fixes a security problem: a malicious server could make Exdock use a lot of CPU.
- Updated the library that agents use to talk to Docker (Hackney 4.15.1). It fixes several known security problems.
- Agents connect again within about a second after a lost connection, instead of 20 seconds. If the server stays away, they wait longer between attempts, up to 20 seconds.
- Agents keep trying after every failure, also after a wrong `AUTH_KEY` or an incompatible release. Once the cause is corrected on the server, they connect without a restart.
- Agents notice within about 40 seconds that a server vanished without closing the connection, instead of 15 minutes or more.
- Metrics charts load faster, above all for long timeframes.
- Notifications are now sent to Loki in groups, at most a second later, and are tried again when Loki does not answer.
- `LOKI_URL` must be a complete address such as `http://loki:3100`, without a user name or password. With any other value the server starts without notifications and says so in its log.

### Fixed

- An agent that loses its connection no longer stops for good when it comes back before the server noticed the loss.
- Metrics charts no longer fail or count points twice when they are read at the moment new measurements are saved to disk.
- The average of CPU, disk, and network in metrics charts is now correct when measurements were missing for a while, the container was created again, or measurements were unevenly spaced. It could be far too low or too high.

### Compatibility and migration

- Server and agent package versions: `0.3.2` from the same source revision.
- Shared runtime/protocol package versions: `0.3.0`.
- Agent compatibility version: `1.2.0`; server accepts `~> 1.2.0`. Agents of `v0.3.1` stay connected, but only the new agent image reconnects faster and keeps trying after every failure.
- There are no new database migrations.
- **A `LOKI_URL` with a user name or password now turns notifications to Loki off.** Remove them from the address before you upgrade.

## [0.3.1]

Follows Docker changes live, and keeps a history of container metrics.

### Added

- Changes made outside Exdock, for example with the Docker command line or Portainer, now show up within a few seconds without a refresh. Stacks from Git notice them just as fast. This needs the new agent image; hosts with an older agent work as before and say so on the home page. Turn it off with "Live Docker updates" in the settings. The refresh buttons stay.
- Metrics: turn them on in the settings to measure every running container each 10 seconds. All pages then show the current use without a refresh, the container list also shows the total disk and network use since each container started, and the new Metrics tab of a container shows charts of CPU, memory, disk, network, and processes, from the last 30 minutes up to 30 days. Disk and network can also be shown as the total for that time. Set `METRICS_INTERVAL_SECONDS` and `METRICS_RETENTION_DAYS` on the server to change how often containers are measured (10 seconds) and how long the history is kept (30 days). Metrics are off by default and need the new agent image.

### Fixed

- A container that is removed and created again keeps its priority and update settings, even if Exdock refreshed the host in between.
- The preview of a stack no longer says that containers would start when you stopped all of its services in Exdock. This needs the new agent image.
- The preview of a takeover no longer says that stopped containers would start. A takeover leaves them stopped, and the preview now shows that.

### Compatibility and migration

- Server and agent package versions: `0.3.1` from the same source revision.
- Shared runtime/protocol package versions: `0.3.0`.
- Agent compatibility version: `1.2.0`; server accepts `~> 1.2.0`. Agents of `v0.3.0` stay connected, but live updates and metrics need the new agent image.
- Startup applies new database migrations. [Back up the database](https://github.com/c2bw/exdock/blob/v0.3.1/docs/BACKUP_RESTORE.md) and `DB_VAULT_KEY` before you upgrade.
- **"Metrics" replaces the setting "Container statistics" and is off after the upgrade, also if you had statistics on.** Until you turn it on, the pages show no CPU, memory, disk, or network use. Hosts with an older agent show none until you upgrade the agent.
- The metrics history is stored in `/metrics`, outside the main database. **Add the volume `exdock_metrics:/metrics` to the server**, or take the new Compose file, before you turn it on. Without the volume, the history is lost when the server container is replaced.

## [0.3.0]

Deploys Compose stacks from Git, and brings a redesigned dashboard. See
[stacks from Git](https://github.com/c2bw/exdock/blob/v0.3.0/docs/GITOPS.md).

### Stacks from Git

- Reads stacks from GitHub, GitLab, or any other Git server, deploys them with Docker Compose on the agents, and restores containers that were changed outside Exdock.
- Decrypts files encrypted with SOPS at the moment of a deployment.
- Takes over existing stacks, for example from Portainer, after a preview.
- A container stopped in Exdock stays stopped through new commits until it is started again.
- Scheduled image updates of these stacks run through Docker Compose and show the old and new image build.
- GitOps can be turned off in the settings. Existing containers keep running, and repositories can be connected before anything is deployed.

### Dashboard and pages

- The home page shows the state of every host at a glance: one square per container, the load of each host, and what needs attention.
- Recent activity stays visible in the sidebar, and the full activity log opens in a panel.
- Containers of a host can be searched and filtered.
- Choose how many log lines to fetch for a container, from 1 to 5000. The default is now 100 instead of 50.
- The releases pages are built around the versions you run.
- A calmer priorities page with colored badges.
- Windows share one design and work on phones. The settings window is grouped by topic and explains each switch. The JSON import has its own window.
- A new light theme, larger small text, and explanations on empty pages and for missing measurements.

### Fixes

- Containers no longer disappear from the dashboard when the tag of their image moves to a newer build and Docker uses the containerd image store.
- Dropdowns, half-filled forms, and open windows keep their state when a page updates or reconnects.
- With Loki notifications enabled, a failed registry refresh no longer crashes the notifier and disconnects every agent.
- A command with invalid arguments fails alone instead of disconnecting every agent.
- After a crash, the agent listener waits for its port instead of failing to restart.
- The container table no longer cuts off the uptime on medium-wide screens.
- Release links of GitLab projects point to the right page.

### Compatibility and migration

- Server and agent package versions: `0.3.0` from the same source revision.
- Shared runtime/protocol package versions: `0.2.0`.
- Agent compatibility version: `1.2.0`; server accepts `~> 1.2.0`. **Upgrade the server and every agent together.**
- To deploy stacks, mount `/opt/exdock/stacks` at the same path in every agent container. The new `compose.release.yml` does this for its own agent.
- The server image now contains `git` and `sops`; the agent image contains Docker Compose.
- Startup applies new database migrations. [Back up the database](https://github.com/c2bw/exdock/blob/v0.3.0/docs/BACKUP_RESTORE.md) and `DB_VAULT_KEY` before you upgrade.
- `release.json` reports the version of the current agent protocol, `1`, in its `wire` field. Earlier releases reported `4`, the version of a retired protocol.
- Removed the code of that retired protocol, which `v0.2.0` no longer used.

## [0.2.0]

Native `NodeWire` agent transport and increased container resource sampling concurrency.

### Features and improvements

- Replaced the custom wire-v4 TCP/TLS socket framing with native `NodeWire` (`Exdock.Wire.V1`, protocol ID `"exdock.agent"`, capabilities `["jobs.v1", "metrics.v1"]`) and explicit connection phases (`:awaiting_ready`, `:ready`).
- Added optional custom TLS server certificate and key configuration (`NODEWIRE_CERT_FILE` and `NODEWIRE_KEY_FILE`) for the agent listener while keeping self-signed certificate generation as the default.
- Added `node_wire.*` transport telemetry metrics for callback duration, queue wait, queue depth, socket writes, received bytes, and admission control.
- Increased default concurrent container resource sampling from 16 to 64 in `Exdock.ClientLib.AsyncBatchScheduler` so Docker stats intervals do not build up long queues on larger nodes.
- Updated project dependencies in the server and standalone agent lockfiles.

### Compatibility and migration

- Server and agent package versions: `0.2.0` from the same source revision.
- Shared runtime/protocol package versions: `0.1.0`.
- Agent compatibility version: `1.1.0`; server accepts `~> 1.1.0`.
- Native transport protocol: `Exdock.Wire.V1` (`NodeWire` `~> 0.1.0`); runtime bundle format: `1`.
- **Breaking transport change**: `Exdock.Wire.V1` is incompatible with `v0.1.1` and earlier agents. Upgrade the server and every agent together.

## [0.1.1]

Initial public release of the current server and standalone Docker agent.

### Features

- Phoenix/LiveView inventory for containers and images across connected agents,
  container logs and resources, registry metadata, and repository release tracking.
- Native Docker start, stop, and restart; recreation with persistent-volume and
  network preservation, replacement readiness checks, rollback, and cleanup alerts.
- Scheduled updates with container priorities and preferences. Finite schedules
  become inactive after their last run and remain inactive across restart.
- Untagged local image support and repository-specific digest comparisons for
  images shared by multiple repository references.
- Serialized container mutations and bounded resource sampling. Reconnection
  waits for active mutations and refreshes state after successful or failed work.
- A source-built quickstart, environment templates, screenshots, security policy,
  and documented upgrade, backup, and restore procedures.

### Compatibility and migration

- Server and agent package versions: `0.1.1` from the same source revision.
- Shared runtime/protocol package versions: `0.1.0`.
- Agent compatibility version: `1.1.0`; server accepts `~> 1.1.0`.
- Wire protocol: `4`; runtime bundle format: `1`.
- Upgrade the server and every agent together; protocol v3 and older are rejected.
- Server startup applies SQLite migrations, including stored repository digests.
  Back up the database and its matching `DB_VAULT_KEY` before upgrading. Keep
  that key stable; rollback across schema changes requires a matching backup.

### Distribution and verification

- The release workflow tests the production server and agent against an isolated
  Docker Engine, exports the passing image pair, and publishes those same images.
- Public images initially target `linux/amd64`; the real Engine suite targets
  Docker `29.8.1`. Other platforms/Engine configurations are not certified by this release.
- The release manifest records the source commit, compatibility versions,
  pinned base images, tested image IDs, and published registry digests.

### Deployment boundary

Use agent connections only on a trusted private network or authenticated tunnel.
Agent TLS currently does not verify server identity. Docker socket access is
administrative access, and the dashboard provides one administrator account.
See `SECURITY.md` and the deployment trust specification before installation.
