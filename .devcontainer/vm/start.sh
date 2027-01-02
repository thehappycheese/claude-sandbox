#!/bin/bash
# Main process of the claude container. Starts the VM that Claude runs in.
# Everything here runs as the unprivileged `dev` user.
set -euo pipefail
run=/run/vm
image=/usr/local/share/sandbox
accel="${VM_ACCEL:-kvm}"   # "tcg" is slow and not a security boundary. Testing only.

if [ "$accel" = kvm ] && ! { [ -r /dev/kvm ] && [ -w /dev/kvm ]; }; then
  echo "Cannot open /dev/kvm: $(ls -ln /dev/kvm 2>&1). Run setup.sh again, then 'up -d claude'." >&2
  exit 1
fi

# A new login key for the VM on every start. It never leaves this tmpfs.
rm -rf "${run:?}"/*
ssh-keygen -q -t ed25519 -N '' -C vm -f "$run/key"
pubkey="$(cut -d' ' -f2 "$run/key.pub")"

# Shares folders with the VM exactly as this container sees them. Read-only and
# masked folders are enforced out here, so not even root in the VM can undo them.
share() {
  /usr/libexec/virtiofsd --socket-path="$run/$1.sock" --shared-dir="$2" \
    --sandbox=none --announce-submounts --inode-file-handles=never --log-level=error &
  for _ in $(seq 100); do [ -S "$run/$1.sock" ] && return; sleep 0.1; done
  echo "virtiofsd did not start for $2" >&2; exit 1
}
share workspace /workspace
share claude-config /home/dev/.claude

# A common baseline CPU (with AVX2) in place of the real model. Nested
# virtualization is off, so the VM has no way to start VMs of its own.
case "$(grep -m1 vendor_id /proc/cpuinfo)" in
  *AuthenticAMD*) cpu="EPYC,model-id=Virtual CPU,-svm" ;;
  *)              cpu="Haswell-noTSX,model-id=Virtual CPU,-vmx" ;;
esac
cpus="${VM_CPUS:-4}"

args=(
  -nodefaults -no-user-config -display none -monitor none -serial stdio -no-reboot
  -machine "q35,accel=$accel,memory-backend=ram,usb=off,vmport=off"
  -cpu "$cpu" -smp "$cpus,sockets=1,cores=$cpus,threads=1"
  -m "${VM_MEMORY:-6G}" -object "memory-backend-memfd,id=ram,size=${VM_MEMORY:-6G},share=on"
  -rtc base=utc,clock=host
  -kernel "$image/vmlinuz"
  -append "console=ttyS0 quiet panic=-1 root=/dev/vda rootfstype=squashfs ro sandbox_key=$pubkey init=/usr/bin/tini -- /usr/local/lib/sandbox/guest-init"
  -drive "id=root,if=none,format=raw,readonly=on,file=$image/guest.squashfs"
  -device virtio-blk-pci,drive=root
  -device virtio-rng-pci
  # The VM can connect only to what this container can: proxy-claude.
  -netdev user,id=net,ipv6=off,hostfwd=tcp:127.0.0.1:2222-:22
  -device virtio-net-pci,netdev=net,romfile=
  -chardev "socket,id=workspace,path=$run/workspace.sock"
  -device vhost-user-fs-pci,chardev=workspace,tag=workspace
  -chardev "socket,id=claude-config,path=$run/claude-config.sock"
  -device vhost-user-fs-pci,chardev=claude-config,tag=claude-config
  -sandbox on,obsolete=deny,elevateprivileges=deny,spawn=deny,resourcecontrol=deny
)
exec qemu-system-x86_64 "${args[@]}"
