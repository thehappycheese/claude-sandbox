#!/bin/bash
# Installed twice in the claude container:
#   vm [command...]   runs a command in the VM, or opens a shell there
#   claude [args...]  the same as `vm claude [args...]`
set -euo pipefail
run=/run/vm
[ "$(basename "$0")" != claude ] || set -- claude "$@"
[ $# -gt 0 ] || set -- bash

# The VM is the untrusted side, so nothing of ours is forwarded into it.
opts=(-F none -i "$run/key" -p 2222 -e none
  -o IdentitiesOnly=yes -o IdentityAgent=none -o ForwardAgent=no -o ForwardX11=no
  -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR
  -o ConnectTimeout=5 -o ServerAliveInterval=30)

if [ ! -e "$run/ready" ]; then
  for i in $(seq 60); do
    if [ -e "$run/key" ] && ssh "${opts[@]}" -n dev@127.0.0.1 true 2>/dev/null; then : > "$run/ready"; break; fi
    [ "$i" != 1 ] || echo "Waiting for the VM to start..." >&2
    sleep 1
  done
  [ -e "$run/ready" ] || { echo "The VM did not start. See: docker compose -f .devcontainer/docker-compose.yml logs claude" >&2; exit 1; }
fi

# Pass on this container's variables (docker-compose.yml `environment`, exec -e).
vars=()
while read -r name; do
  case "$name" in
    HOME|HOSTNAME|PATH|PWD|OLDPWD|SHLVL|USER|LOGNAME|SHELL|TERM|_|VM_*) ;;
    *) vars+=("$name=${!name}") ;;
  esac
done < <(compgen -e)

dir=/workspace
case "$PWD" in /workspace/*) dir="$PWD" ;; esac
tty=-T
if [ -t 0 ] && [ -t 1 ]; then tty=-t; fi
exec ssh "${opts[@]}" "$tty" dev@127.0.0.1 \
  "cd $(printf %q "$dir") && exec env $(printf '%q ' "${vars[@]}" "$@")"
