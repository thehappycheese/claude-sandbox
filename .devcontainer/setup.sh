#!/bin/sh
# Run once per clone, on your machine:  sh .devcontainer/setup.sh [name]
# Writes .devcontainer/.env, which git ignores.
set -eu
cd "$(dirname "$0")"

# Docker project names: lowercase letters, digits, - and _, starting with a
# letter or digit.
clean() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | tr -c 'a-z0-9_-' '-' | sed 's/^[^a-z0-9]*//; s/-*$//'; }

old=""
[ ! -f .env ] || old="$(sed -n 's/^SANDBOX_NAME=//p' .env | tr -d '\r')"
default="${old:-$(clean "$(basename "$(cd .. && pwd)")")}"

if [ $# -gt 0 ]; then
  name="$1"
else
  printf 'Sandbox name [%s]: ' "$default"
  read -r name || name=""
fi
name="$(clean "${name:-$default}")"
[ -n "$name" ] || { echo "That name has no usable characters." >&2; exit 1; }

# On native Linux the containers must use your ids to write to the workspace.
# Docker Desktop (Mac/Windows) maps ownership itself.
uid=1000 gid=1000
if [ "$(uname -s)" = Linux ] && [ "$(id -u)" -ne 0 ]; then uid="$(id -u)" gid="$(id -g)"; fi

# Claude's VM needs /dev/kvm. Docker Desktop has its own, so ask Docker if this
# machine does not show one.
kvm="$(stat -c %g /dev/kvm 2>/dev/null || docker run --rm --device /dev/kvm ubuntu:24.04 stat -c %g /dev/kvm 2>/dev/null || true)"
kvm="$(printf '%s' "$kvm" | tr -d '\r')"
[ -n "$kvm" ] || { echo "No /dev/kvm. Claude's VM needs hardware virtualization: see the README." >&2; exit 1; }

[ -e ../.git ] || git init -q ..

printf 'SANDBOX_NAME=%s\nDEV_UID=%s\nDEV_GID=%s\nKVM_GID=%s\n' "$name" "$uid" "$gid" "$kvm" > .env
echo "Wrote .devcontainer/.env:"
sed 's/^/  /' .env
if [ -n "$old" ] && [ "$old" != "$name" ]; then
  echo "Renamed from '$old'. Claude's login and history stay in the volume ${old}_claude-config."
fi
if docker volume inspect "${name}_claude-config" >/dev/null 2>&1 && [ "$old" != "$name" ]; then
  echo "WARNING: a sandbox called '$name' already exists on this machine. Unless you"
  echo "want to share its Claude login and history, run this again with another name."
fi
