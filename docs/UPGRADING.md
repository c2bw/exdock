# Upgrade

**The server and every agent must run the same release.** An agent of an
incompatible release cannot connect until it is upgraded. Your containers keep
running in the meantime.

1. Read the [changelog](../CHANGELOG.md), especially **Compatibility and
   migration**.
2. [Back up](BACKUP_RESTORE.md) the database and `.env`.
3. Download the Compose file of the new release. It can contain new settings:

   ```sh
   TAG=vX.Y.Z   # the new release
   curl -fsSLO "https://github.com/c2bw/exdock/releases/download/$TAG/compose.release.yml"
   ```

   If you keep your own Compose file, add the volume `exdock_metrics:/metrics` to the
   server. It holds the history of container metrics.

4. Set the same version as `EXDOCK_RELEASE_TAG` in `.env`.
5. Upgrade the server and its local agent:

   ```sh
   docker compose pull
   docker compose up -d
   ```

6. Right after that, upgrade the agents on your other hosts. Pull the new image,
   remove the old container, and start it again with
   [the same command](INSTALL.md#2-start-the-agent-on-the-new-host) and the new tag:

   ```sh
   docker pull ghcr.io/c2bw/exdock_client:vX.Y.Z
   docker rm -f exdock-agent
   ```

7. Check that every host is back in the dashboard.

The database is migrated when the server starts.

**If your `.env` has no `COMPOSE_FILE`**, you installed Exdock before the current
quick start. Add these lines, so that the short commands above find your
installation:

```dotenv
COMPOSE_PROJECT_NAME=exdock
COMPOSE_FILE=compose.release.yml
```

**If you built from source**, check out the new version, run
`docker compose up -d --build`, and rebuild the agent image for your other hosts.

## Go back

A migrated database does not work with an older release. To go back, restore the
backup you made in step 2 together with the images it belongs to. See
[restore](BACKUP_RESTORE.md#restore-into-a-separate-volume).
