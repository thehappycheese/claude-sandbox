#!/bin/bash
# First script to run inside the VM, as the VM's own root. Mounts everything,
# then starts the SSH server that `vm` and `claude` connect through.
# If it fails the VM stops, and the container with it.
set -euo pipefail
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
trap 'echo "guest-init failed at line $LINENO"' ERR

mount -t proc -o nosuid,nodev,noexec proc /proc
mount -t sysfs -o nosuid,nodev,noexec,ro sysfs /sys
mkdir -p /dev/pts /dev/shm
mount -t devpts -o nosuid,noexec,gid=5,mode=620,ptmxmode=666 devpts /dev/pts
mount -t tmpfs -o nosuid,nodev tmpfs /dev/shm
ln -sfn /proc/self/fd /dev/fd
mount -t tmpfs -o nosuid,nodev,mode=755 tmpfs /run
mount -t tmpfs -o nosuid,nodev,size=2g tmpfs /tmp
mount -t tmpfs -o "nosuid,nodev,size=2g,mode=700,uid=$(id -u dev),gid=$(id -g dev)" tmpfs /home/dev

for m in /usr/local/lib/sandbox/modules/*.ko; do insmod "$m"; done
echo 1 > /proc/sys/kernel/modules_disabled
echo 1 > /proc/sys/kernel/dmesg_restrict
echo 0 > /proc/sys/user/max_user_namespaces

mount -t virtiofs -o nosuid,nodev workspace /workspace
install -d -o dev -g dev -m 0700 /home/dev/.claude
mount -t virtiofs -o nosuid,nodev claude-config /home/dev/.claude

hostname sandbox
ip link set lo up
ip link set eth0 up
ip addr add 10.0.2.15/24 dev eth0
ip route add default via 10.0.2.2

# Follow the host's clock, which jumps when your machine sleeps.
while sleep 30; do
  rtc="$(cat /sys/class/rtc/rtc0/since_epoch)"
  drift=$(( rtc - $(date +%s) ))
  if [ "${drift#-}" -gt 2 ]; then date -s "@$rtc" >/dev/null; fi
done &

mkdir -m 0755 /run/sshd
ssh-keygen -q -t ed25519 -N '' -f /run/sshd/host_key
key="$(sed -n 's/.*sandbox_key=\([^ ]*\).*/\1/p' /proc/cmdline)"
echo "ssh-ed25519 $key" > /run/sshd/authorized_keys
echo "VM ready"
exec /usr/sbin/sshd -D -e -f /usr/local/lib/sandbox/sshd_config
