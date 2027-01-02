# Claude Sandbox - Template Repo

This is a vscode devcontainers configuration for sandboxing Claude Code.
This is an intentionally restrictive sandbox with tightly controlled egress.

This image is configured with a small mount of tooling for working with nodejs / typescript. The agent has access to node, playwright, tsc, esbuild.

To get started go to [.devcontainer/README.md](.devcontainer/README.md) and follow the setup instructions carefully.

```mermaid
flowchart TB
    vscode["VS Code on your machine"]
    term["Terminal on your machine"]

    subgraph editor["editor container"]
        tools["VS Code server, git, node, tsc"]
    end

    subgraph claude["claude container"]
        subgraph vm["QEMU VM: own kernel, generic CPU"]
            cc["Claude Code"]
        end
    end

    subgraph ws["Shared workspace folder"]
        src["src/<br/>both can write"]
        levels["levels/<br/>masked: looks empty to Claude"]
        ro[".git/ .vscode/ .devcontainer/<br/>read-only for Claude"]
    end

    pe["proxy-editor"]
    pc["proxy-claude"]
    vshosts(["VS Code hosts only"])
    anthosts(["Anthropic hosts only"])

    vscode -->|docker exec| tools
    term -->|"docker exec, then SSH"| cc

    tools --> pe --> vshosts
    cc --> pc --> anthosts

    tools <--->|read and write| src
    tools <--->|read and write| levels
    tools <--->|"read; write .git only"| ro

    cc <--->|read and write| src
    cc -..->|sees an empty folder| levels
    cc --->|read only| ro

    classDef new fill:#EEEDFE,stroke:#534AB7,color:#26215C
    class vm,cc,levels new
```