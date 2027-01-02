#!/bin/bash
# Checks the sandbox from the inside. Run it in the claude container:
#   docker compose -f .devcontainer/docker-compose.yml exec claude bash .devcontainer/verify.sh
# It checks that container first, then runs itself again inside the VM.
fail=0
ok()   { echo "ok    $1"; }
bad()  { echo "FAIL  $1"; fail=1; }
yes()  { local m=$1; shift; if "$@" >/dev/null 2>&1; then ok "$m"; else bad "$m"; fi; }
no()   { local m=$1; shift; if "$@" >/dev/null 2>&1; then bad "$m"; else ok "$m"; fi; }
get()  { curl -sk -o /dev/null --max-time 15 "$@"; }
st()   { grep -qE "$1" /proc/self/status; }

if [ "${1:-}" != in-vm ]; then
  echo "== container around the VM"
  yes "not root"                               test "$(id -u)" -ne 0
  yes "no capabilities, even in bounding set"  st '^CapBnd:\s+0+$'
  yes "no-new-privileges set"                  st '^NoNewPrivs:\s+1$'
  yes "seccomp filter active"                  st '^Seccomp:\s+2$'
  no  "root filesystem is read-only"           touch /usr/local/bin/x
  no  "no Docker socket"                       test -e /var/run/docker.sock
  no  "no VS Code sockets or server"           sh -c 'ls -d /tmp/vscode-* /run/user/*/vscode-* ~/.vscode-server | grep .'
  no  "no default route"                       awk '$2=="00000000"{f=1} END{exit !f}' /proc/net/route
  no  "direct internet blocked"                get --noproxy '*' https://1.1.1.1
  echo "== inside the VM"
  # Masked folders are the tmpfs mounts under /workspace.
  mapfile -t masked < <(awk '$3=="tmpfs" && $2 ~ "^/workspace/" {print $2}' /proc/mounts)
  vm bash .devcontainer/verify.sh in-vm "$(grep -m1 'model name' /proc/cpuinfo)" "${masked[@]}" || fail=1
  exit $fail
fi

host_cpu=$2; shift 2
yes "not root"                               test "$(id -u)" -ne 0
yes "no capabilities in use"                 st '^CapPrm:\s+0+$'
yes "no-new-privileges set"                  st '^NoNewPrivs:\s+1$'
no  "host CPU model is hidden"               grep -qxF "$host_cpu" /proc/cpuinfo
yes "virtual hardware only"                  grep -q QEMU /sys/class/dmi/id/sys_vendor
no  "no KVM device"                          test -e /dev/kvm
no  "root filesystem is read-only"           touch /usr/local/bin/x
yes "workspace is writable"                  sh -c 'f=$(mktemp -p /workspace .verify.XXXXXX) && rm "$f"'
no  ".devcontainer is read-only"             touch /workspace/.devcontainer/x
no  ".vscode is read-only"                   touch /workspace/.vscode/x
no  ".git is read-only"                      touch /workspace/.git/x
for d in "$@"; do
  yes "masked and empty: $d"                 sh -c 'test -d "$1" && test -z "$(ls -A "$1")"' - "$d"
  no  "masked and read-only: $d"             touch "$d/x"
done
no  "external DNS does not resolve"          getent hosts example.com
no  "direct internet blocked"                get --noproxy '*' https://1.1.1.1
no  "proxy refuses unlisted domain"          get https://example.com
no  "proxy refuses raw IP"                   get https://1.1.1.1
no  "proxy refuses plain HTTP"               get -f http://api.anthropic.com
no  "proxy refuses other ports"              get https://api.anthropic.com:8443
no  "proxy refuses mismatched SNI"           get --connect-to example.com:443:api.anthropic.com:443 https://example.com
yes "api.anthropic.com reachable"            get https://api.anthropic.com
exit $fail
