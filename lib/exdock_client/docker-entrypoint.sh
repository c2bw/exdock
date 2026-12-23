#!/bin/sh
set -eu

docker_socket=/var/run/docker.sock
run_as=nonroot:nonroot

if [ -S "$docker_socket" ]; then
  socket_gid="$(stat -c '%g' "$docker_socket")"
  socket_group="$(awk -F: -v gid="$socket_gid" '$3 == gid { print $1; exit }' /etc/group)"

  if [ -z "$socket_group" ]; then
    socket_group=docker_socket
    addgroup -S -g "$socket_gid" "$socket_group"
  fi

  run_as="nonroot:$socket_group"
fi

# Compose files from Git are written here by the unprivileged agent user. The
# folder only counts when it is mounted from the host.
stacks_dir="${STACKS_DIR:-/opt/exdock/stacks}"
if [ -d "$stacks_dir" ]; then
  chown nonroot:nonroot "$stacks_dir"
fi

# The Docker CLI looks for registry credentials in the home folder.
export HOME=/home/nonroot

exec su-exec "$run_as" "$@"
