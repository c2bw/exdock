# Stacks from Git

Exdock can deploy your Compose stacks from a Git repository and keep them that
way. Git is the only place where a stack is edited. Exdock shows the files
read-only and runs the real Docker Compose on each node.

## Set up

1. Upgrade the server and every agent together. Each agent needs the
   [stacks folder](../lib/exdock_client/README.md#stacks-from-git) mounted.
2. Create a repository with one folder per node and one folder per stack:

   ```text
   docker-host-1/            the NODE_NAME of the agent
     web/                    the stack, also its Compose project name
       compose.yaml
       .env                  optional, can be encrypted
       conf/nginx.conf       any other file the stack mounts
   docker-host-2/
     media/
       compose.yaml
   ```

3. Create a token that can only read this repository. On GitHub, use a
   fine-grained token with **Contents: read-only**. On GitLab, use a deploy
   token or project access token with the `read_repository` scope. A deploy token
   also needs its username. Public repositories need none.
4. In Exdock, open **Stacks**, choose **Connect repository**, and enter the
   `https://` address, the branch, and the token.

To replace the token later, use the key button of the repository. If you leave the
token empty there, the saved one stays. Tick **Remove the saved token** to delete it.

Stacks that do not exist on a node yet are deployed right away. If containers of
a stack with that name already exist, Exdock waits for you to
[take the stack over](#move-from-portainer).

Stack folder names may contain lowercase letters, digits, dashes, and
underscores. Symbolic links and submodules are not supported, neither inside a
stack nor in place of its folder. If you replace the folder of a stack with one,
the stack keeps running unchanged and Exdock shows the problem. A stack can hold up to 64 MB of files. Nodes with an agent of version 0.3.2 or older
accept 12 MB until you update the agent.

## What happens when

| Event | Result |
| --- | --- |
| A commit changes a stack | It is deployed at the next check. Other stacks are left alone. |
| You stop a container in Exdock | It stays stopped, through new commits too, until you press **Start**. It then starts on the newest version. |
| A container is stopped, changed, or deleted outside Exdock | Exdock restores it, usually within a minute or two. |
| A deployment fails | The error is shown and Exdock tries three times. To go back, revert the commit: Exdock then deploys the earlier version again, which also removes what the failed deployment left behind. |
| A node is offline | It catches up when it reconnects. |
| Git cannot be reached | Nothing changes on the nodes. |
| A stack is deleted from Git | Its containers are removed. **Its volumes are kept.** |
| A commit would remove every stack of a node | Exdock asks you first. |
| You pause a stack | Exdock leaves it alone until you resume it. |
| You disconnect the repository | The containers keep running and Exdock no longer manages them. |

Exdock checks Git every three minutes. Set `GIT_CHECK_INTERVAL_SECONDS` on the
server to change that, or use the button in Exdock to check at once.

Things to know:

- **Renaming a stack folder makes it a different stack.** The old containers are
  removed and new ones start with new, empty volumes. The old volumes stay on the
  node.
- Files that came from Git are replaced or deleted with Git. Files that your
  containers write next to them are never touched. If a commit adds a file where
  such a file already exists, the deployment fails and nothing is changed, unless
  both have the same content and permissions. Git then manages the file.
- A service that runs once and exits, such as a migration, runs again at each
  deployment. That is how Docker Compose works.
- Exdock's own containers are never changed through Git. Keep updating Exdock
  yourself.

## Turn GitOps on or off

The **GitOps** switch is in **Settings**, and it is on by default. You can turn it
off to use Exdock without GitOps, or to connect your repositories before anything
is deployed.

While it is off:

- Exdock does not check Git by itself and does not deploy, repair, or remove
  anything. A deployment that is already running still finishes.
- Your containers keep running. You can start, stop, recreate, and update them like
  all others, on the schedule too.
- The **Stacks** page still works. A repository is read when you connect it, save
  its token, or use the button to check it. You can also preview a takeover.

When you turn it on, Exdock reads Git first and then **applies the newest commit**.
That undoes other changes made to these containers in the meantime and removes
stacks that were deleted from Git. Containers you stopped in Exdock stay stopped.
Stacks that need your approval still wait for it.

Importing settings that were exported before this switch existed turns GitOps on.

## Image updates

Git decides the image tag. Exdock keeps that tag current, with the schedule and
priorities you set under **Automation**. For stacks from Git, updates run through
Docker Compose. The stack history and the activity log show the old and the new
image build.

When Compose runs for another reason, such as a commit, it also moves containers
to a newer build if that build is already on the node. This is standard Compose
behavior. Use fixed version tags for anything that must not move on its own.

## Secrets

Encrypt secrets with [SOPS](https://github.com/getsops/sops) before you commit
them. Only the server has the key. It decrypts a file at the moment of a
deployment. The database and the pages of Exdock only hold the encrypted form.

1. Create a key with [age](https://github.com/FiloSottile/age):

   ```sh
   age-keygen -o exdock.key
   ```

2. Set the line that starts with `AGE-SECRET-KEY-` as `SOPS_AGE_KEY` on the
   Exdock server and recreate the server container. Keep a copy of the key in a
   safe place. **Without it, nobody can read the encrypted files.**
3. Put the public key in a `.sops.yaml` at the root of the repository:

   ```yaml
   creation_rules:
     - age: age1...
   ```

4. Encrypt the file, and use `sops edit` to change it later:

   ```sh
   sops encrypt --in-place docker-host-1/web/.env
   ```

SOPS detects the file type by its name. Encrypted YAML, JSON, INI, and `.env`
files work, and so does any other file in the binary form of SOPS. Other SOPS
settings, such as `SOPS_AGE_KEY_FILE`, are passed on as well.

If the key is missing or wrong, the deployment stops with an error before the
node is contacted. The running stack is not touched.

On the node, the decrypted files are in the stacks folder, because Docker has to
read them. Only the agent and root can open that folder. Exdock hides decrypted
values of five or more characters in the output of Docker Compose. It cannot hide
what an application writes to its own log, and anyone who can use Docker on the
node can read the environment of its containers.

## Move from Portainer

Move one stack at a time. Exdock changes nothing until you approve it.

1. **Turn off automatic updates of the stack in Portainer** (GitOps updates and
   webhooks), and any other updater such as Watchtower. Otherwise two tools change
   the same containers.
2. Copy the Compose file from Portainer to
   `<node name>/<stack name>/compose.yaml`. The folder must have **exactly the
   stack name Portainer uses**, since the names of the volumes depend on it.
3. Put the environment variables of the Portainer stack into a `.env` file in the
   same folder, and [encrypt it](#secrets) if it contains secrets. Portainer names
   its own file `stack.env`; if the Compose file refers to that name, change it.
4. Check relative mounts such as `./config`. They now refer to the stack's folder
   in Git. Commit configuration files there. For data, use the absolute path where
   it is today.
5. Commit and push. The stack appears in Exdock as **Needs approval**.
6. Open it and choose **Preview changes**. Exdock shows what Docker Compose would
   do, and warns if a container would use a different volume or folder than today.
   If there is a warning, correct the file and preview again. Containers that are
   stopped are left out, because a takeover does not start them.
7. Choose **Take over**. Containers that are stopped at that moment stay stopped.

**Do not delete the stack in Portainer afterwards.** That can remove the
containers Exdock now manages. Leave the entry there, and remove Portainer
itself once all stacks have moved.

Back up important volumes first, as before any migration.

## Problems

| Message | What to do |
| --- | --- |
| The repository was not found, or the token cannot read it | Check the address, and whether the token expired or lacks read access. |
| Node offline | The agent is not connected, or the first folder does not match its `NODE_NAME`. |
| Cannot decrypt | Follow the message. Encrypt the file for the server's key, or correct `SOPS_AGE_KEY`. |
| The stacks folder is not mounted | Mount `/opt/exdock/stacks` at the same path in the agent container. |
| The agent on this node is too old for a stack of this size | Update the agent to the version of the server. |
| Cannot update a file: a file that did not come from Git already exists there | Move the file out of the stack's folder on the node, or rename the one in Git. Then press **Retry now**. |
| An image cannot be pulled from a private registry | Give the agent the [registry credentials](../lib/exdock_client/README.md#stacks-from-git). |
