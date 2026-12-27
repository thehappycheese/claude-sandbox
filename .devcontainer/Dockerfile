FROM ubuntu:24.04 AS base
ARG DEV_UID=1000
ARG DEV_GID=1000
# Add your project's toolchain here (nodejs, build-essential, ...). There is no
# root and no apt at runtime, by design.
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      ca-certificates curl git jq less procps python3 ripgrep \
 && rm -rf /var/lib/apt/lists/*
# Drop the stock `ubuntu` user (uid 1000) and every setuid/setgid bit.
RUN (userdel -r ubuntu 2>/dev/null || true) \
 && groupadd -o -g "$DEV_GID" dev \
 && useradd -o -m -u "$DEV_UID" -g "$DEV_GID" -s /bin/bash dev \
 && git config --system --add safe.directory /workspace \
 && find / -xdev -perm /6000 -type f -exec chmod a-s {} +
WORKDIR /workspace

# Fetches the same package npm would, but pinned by hash and with no Node.js
# or install scripts involved.
FROM base AS claude-download
ARG CLAUDE_VERSION=2.1.355
ARG SHA512_X64=CSrXimA9mQr3AwlocgHq2Z0lIgEx23ISql434RXyrbVCVShcg5UWKJc0whjK9r5rrqsnTHjNV8lUPGOm6u+tjQ==
ARG SHA512_ARM64=gNPofWp8akdE9/EkbIW+KE+Ib1lLcmmFZ0DatuU1LU4JxlPlVY8omN4Oxq/JfhqzUgCao64spdrxzQCP3jqxag==
RUN set -eu; \
    case "$(dpkg --print-architecture)" in \
      amd64) a=x64;   want="$SHA512_X64" ;; \
      arm64) a=arm64; want="$SHA512_ARM64" ;; \
      *) echo "unsupported architecture" >&2; exit 1 ;; \
    esac; \
    p="claude-code-linux-$a"; \
    curl -fsSL -o /tmp/c.tgz "https://registry.npmjs.org/@anthropic-ai/$p/-/$p-$CLAUDE_VERSION.tgz"; \
    got="$(sha512sum /tmp/c.tgz | cut -d' ' -f1 | python3 -c 'import sys,base64;print(base64.b64encode(bytes.fromhex(sys.stdin.read().strip())).decode())')"; \
    [ "$got" = "$want" ] || { echo "HASH MISMATCH: got $got" >&2; exit 1; }; \
    tar -xzf /tmp/c.tgz -C /tmp package/claude; \
    install -m 0755 /tmp/package/claude /usr/local/bin/claude

# esbuild is a single static binary, so it needs no Node.js either.
FROM base AS esbuild-download
ARG ESBUILD_VERSION=0.28.2
ARG SHA512_X64=4xTZr1FUmSoQW4XIWmit3tzQrUTZM+N3P0XV8xROKYF50XfI7xeO90+1bZvNwxIufQ9hDQVRJH5YhgPVF8A/HQ==
ARG SHA512_ARM64=pW4AC0P3it8c7do9MVM4p51FzHzdM/TZrerurgRcHJ2WTa1VQ1CIq18xncfpBJw4ojkiZZrKW2yIBWBP92j6Ug==
RUN set -eu; \
    case "$(dpkg --print-architecture)" in \
      amd64) a=x64;   want="$SHA512_X64" ;; \
      arm64) a=arm64; want="$SHA512_ARM64" ;; \
      *) echo "unsupported architecture" >&2; exit 1 ;; \
    esac; \
    curl -fsSL -o /tmp/e.tgz "https://registry.npmjs.org/@esbuild/linux-$a/-/linux-$a-$ESBUILD_VERSION.tgz"; \
    got="$(sha512sum /tmp/e.tgz | cut -d' ' -f1 | python3 -c 'import sys,base64;print(base64.b64encode(bytes.fromhex(sys.stdin.read().strip())).decode())')"; \
    [ "$got" = "$want" ] || { echo "HASH MISMATCH: got $got" >&2; exit 1; }; \
    tar -xzf /tmp/e.tgz -C /tmp package/bin/esbuild; \
    install -m 0755 /tmp/package/bin/esbuild /usr/local/bin/esbuild

# Node.js tools for both containers (Playwright goes to Claude's only). npm is
# used here, at build time, and left behind.
FROM node:24-bookworm-slim AS js-tools
ENV PLAYWRIGHT_BROWSERS_PATH=/opt/browsers
RUN npm install -g --ignore-scripts typescript@5.9.3 playwright@1.56.1 \
 && playwright install --only-shell chromium

FROM base AS claude
ENV PLAYWRIGHT_BROWSERS_PATH=/opt/browsers NODE_PATH=/usr/local/lib/node_modules
# Only node itself is copied, so there is no npm, npx or corepack here.
COPY --from=js-tools /usr/local/bin/node /usr/local/bin/node
COPY --from=js-tools /usr/local/lib/node_modules/typescript /usr/local/lib/node_modules/typescript
COPY --from=js-tools /usr/local/lib/node_modules/playwright /usr/local/lib/node_modules/playwright
COPY --from=js-tools /opt/browsers /opt/browsers
# install-deps adds Chromium's system libraries, so clear setuid bits again.
RUN ln -s ../lib/node_modules/typescript/bin/tsc /usr/local/bin/tsc \
 && ln -s ../lib/node_modules/playwright/cli.js /usr/local/bin/playwright \
 && playwright install-deps chromium \
 && rm -rf /var/lib/apt/lists/* \
 && find / -xdev -perm /6000 -type f -exec chmod a-s {} +
COPY --from=esbuild-download /usr/local/bin/esbuild /usr/local/bin/esbuild
COPY --from=claude-download /usr/local/bin/claude /usr/local/bin/claude
COPY managed-settings.json /etc/claude-code/managed-settings.json
RUN chmod 0644 /etc/claude-code/managed-settings.json \
 && install -d -o dev -g dev -m 0700 /home/dev/.claude
USER dev

FROM base AS editor
# As above: node without npm, npx or corepack.
COPY --from=js-tools /usr/local/bin/node /usr/local/bin/node
COPY --from=js-tools /usr/local/lib/node_modules/typescript /usr/local/lib/node_modules/typescript
RUN ln -s ../lib/node_modules/typescript/bin/tsc /usr/local/bin/tsc
COPY --from=esbuild-download /usr/local/bin/esbuild /usr/local/bin/esbuild
USER dev