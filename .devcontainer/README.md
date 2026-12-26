# Claude Code sandbox

```
your machine
 ├─ VS Code ── docker exec ──> editor ──> proxy-editor ──> VS Code hosts only
 └─ terminal ─ docker exec ──> claude ──> proxy-claude ──> Anthropic hosts only
                                 └── shares only the workspace folder with editor
```

VS Code puts sockets inside any container it attaches to, and those lead back to
your machine. So Claude runs in a container VS Code never enters.

## Setup

Needs Docker Engine 28 or newer (`docker version`), a current Docker Compose v2,
and the VS Code Dev Containers extension.

1. Create a repository with GitHub's **Use this template** button and clone it.
2. From the folder, run `sh .devcontainer/setup.sh`. It asks for a name (default:
   the folder's name) and writes `.devcontainer/.env`, which git ignores. Nothing
   starts until that file exists. On Windows, use Git Bash or WSL, or copy
   `.env.example` to `.env` and fill it in.
3. Add this to your VS Code **user** settings:

   ```json
   "dev.containers.copyGitConfig": false,
   "dev.containers.gitCredentialHelperConfigLocation": "none",
   "dev.containers.dockerCredentialHelper": false
   ```

4. Open the folder in VS Code and run **Dev Containers: Reopen in Container**.
5. In a terminal **on your machine**, not in VS Code's container, from the folder:

   ```
   docker compose -f .devcontainer/docker-compose.yml exec claude bash .devcontainer/verify.sh
   docker compose -f .devcontainer/docker-compose.yml exec claude claude
   ```

   Every check should say `ok`. To sign in, open the printed URL in your browser
   and paste the code back.

Closing VS Code stops the whole stack, Claude included. To use Claude without
VS Code, run `docker compose -f .devcontainer/docker-compose.yml up -d --build`.

## Rules that keep it working

- Do not install the Claude Code extension or CLI in the VS Code container.
- Do not mount the Docker socket, your home directory, `~/.ssh` or cloud
  credentials into any of these containers.
- Keep production secrets out of the workspace. Anything Claude can read is sent
  to Anthropic's API and could leave through it.
- Read Claude's changes before you run anything, in either container and above
  all on your own machine. Look hard at `package.json` scripts, Makefiles,
  `.envrc`, test configuration, symlinks and any new `.devcontainer.json`.
- Edit `.devcontainer/` and `.vscode/` from your machine. They are read-only in
  both containers.

## What is installed

Both containers have git, curl, jq, ripgrep, Python 3 and esbuild. Claude's also
has Node.js, `tsc`, and Playwright with headless Chromium.

Neither has npm. Claude still has `curl`, so what really stops it fetching
packages is the proxy: keep the registries in `proxy/allow-claude.txt` commented
out.

Scripts outside a project's own `node_modules` must use `require("playwright")`;
Node.js ignores the global folder for `import`. To check that Chromium starts:

```
docker compose -f .devcontainer/docker-compose.yml exec claude node -e 'require("playwright").chromium.launch().then(b=>{console.log("ok",b.version());return b.close()})'
```

## Everyday changes

| To do this | Change this |
| --- | --- |
| Allow Claude another domain | `proxy/allow-claude.txt`, then restart `proxy-claude` |
| See what Claude connected to | `docker compose -f .devcontainer/docker-compose.yml logs -f proxy-claude` |
| Add a language or tool | the `apt-get install` list in `Dockerfile` (both containers), then rebuild |
| Change the Node.js tools | the `js-tools` stage in `Dockerfile`. A new package also needs its own `COPY` line in the `claude` stage |
| Rebuild Claude's container, keeping its login and history | `docker compose -f .devcontainer/docker-compose.yml up -d --build --no-deps claude` |
| Let Claude commit | `read_only: false` on the `.git` mount. Claude can then plant git hooks, which run if you use git on your machine |
| Update Claude Code | `CLAUDE_VERSION` and both hashes in `Dockerfile`, then rebuild |
| Delete Claude's login **and session history** | `docker compose -f .devcontainer/docker-compose.yml down -v` |

Version and hash for an update (repeat with `arm64`):

```
curl -s https://registry.npmjs.org/@anthropic-ai/claude-code-linux-x64/latest | jq -r '.version, .dist.integrity'
```

Leave the `sha512-` prefix off when you paste the hash. esbuild works the same
way, with the package `@esbuild/linux-x64`. Only its command line is installed;
`import "esbuild"` in a Node.js script needs the npm package.

## Going further

- **gVisor**: install it and uncomment `runtime: runsc`. Claude's system calls
  then hit a userspace kernel instead of yours. Run `verify.sh` again after; the
  checks that read `/proc` may report differently.
- **Rootless Docker** (Linux): an escape lands as your user, not root.
- **A separate VM**: run Docker and VS Code inside one. This is the only option
  here that also contains an attack through VS Code itself.