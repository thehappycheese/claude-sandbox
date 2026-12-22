#!/bin/sh
set -eu
# Squid needs some certificate before it will look at SNI. Traffic is never
# decrypted, so nothing trusts this one and it is discarded with the container.
openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -subj /CN=unused \
  -keyout /run/squid/unused.pem -out /run/squid/crt.pem 2>/dev/null
cat /run/squid/crt.pem >> /run/squid/unused.pem
exec squid -N -f /etc/squid/squid.conf
