FROM ubuntu:24.04
RUN apt-get update \
 && apt-get install -y --no-install-recommends squid-openssl openssl ca-certificates \
 && rm -rf /var/lib/apt/lists/*
COPY squid.conf /etc/squid/squid.conf
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod 0644 /etc/squid/squid.conf && chmod 0755 /usr/local/bin/entrypoint.sh
USER proxy
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
