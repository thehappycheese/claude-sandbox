# Claude Code sandbox

```
your machine
 ├─ VS Code ── docker exec ──> editor ──> proxy-editor ──> VS Code hosts only
 └─ terminal ─ docker exec ──> claude ──> proxy-claude ──> Anthropic hosts only
                                │ └── QEMU virtual machine, where Claude Code runs
                                └── shares only the workspace folder with editor
```

VS Code puts sockets inside any container it attaches to, and those lead back to
your machine. So Claude runs in a container VS Code never enters.

Inside that container Claude gets a virtual machine with its own kernel, a
generic CPU and virtual hardware, so it cannot read your machine's details (except disk usage, and timezone via file metadata in .git). It
can still tell that it is in a VM, and whether your CPU is Intel or AMD.

## Setup

Needs Docker Engine 28 or newer (`docker version`), a current Docker Compose v2,
the VS Code Dev Containers extension, and an x86-64 machine where Docker can use
`/dev/kvm`:

- **Linux**: turn on virtualization (VT-x or AMD-V) in the BIOS if
  `ls /dev/kvm` finds nothing.
- **Windows 11**: may work through WSL 2 with nested virtualization. Untested.
- **Mac**: not supported.

1. Create a repository with GitHub's **Use this template** button and clone it.
2. From the folder, run `sh .devcontainer/setup.sh`. It asks for a name (default:
   the folder's name) and writes `.devcontainer/.env`, which git ignores. Nothing
   starts until that file exists. If you set this up before the VM was added, run
   it again. On Windows, use Git Bash or WSL, or copy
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

   The first command may wait a few seconds for the VM. Every check should say
   `ok`. To sign in, open the printed URL in your browser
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

## Working with the VM

`claude` in the claude container is a small script that runs the real one in the
VM. `vm` does the same for any other command:

```
docker compose -f .devcontainer/docker-compose.yml exec claude vm            # a shell
docker compose -f .devcontainer/docker-compose.yml exec claude vm git status
```

- **File watchers miss edits made in VS Code.** Changes do arrive within about a
  second, but without a notification. Use polling in the VM, for example
  `tsc --watch --watchFile fixedPollingInterval --watchDirectory fixedPollingInterval`.
- **Only `/workspace` and Claude's login and history are kept.** Everything else
  is read-only, or is lost when the container stops.
- **Memory**: the VM takes up to `VM_MEMORY` and may hold on to it until it stops.
  Change that and `VM_CPUS` in `docker-compose.yml`, keeping `mem_limit` about
  2 GB above `VM_MEMORY`.
- **Environment variables** go in `docker-compose.yml` under `environment`. `ENV`
  lines in the `Dockerfile` do not reach the VM.
- **If it does not start**, see
  `docker compose -f .devcontainer/docker-compose.yml logs claude`.

## How to mask folders in the repository

A masked folder looks empty and read-only to Claude. You, VS Code and anything
running in the editor container still see and change the real files. Use it for
content that belongs in the repository but that Claude should not touch, such as
levels saved by a game's level editor.

1. Put the content in a folder at the **top level** of the repository, such as
   `levels/`, and make sure it exists. If it does not, Docker creates it, owned
   by root.
2. In `docker-compose.yml`, add one line per folder to `tmpfs` in the `claude`
   service. An example is there, commented out:

   ```yaml
       tmpfs:
         # ...existing lines...
         - /workspace/levels:ro,size=4k
   ```

   Keep the `ro`. Without it Claude can write files there that vanish on restart.
   Do not add the line to `editor`.
3. Apply it from your machine. This restarts Claude's container:

   ```
   docker compose -f .devcontainer/docker-compose.yml up -d claude
   ```

4. Check it. `verify.sh` finds masked folders by itself and lists each one:

   ```
   docker compose -f .devcontainer/docker-compose.yml exec claude bash .devcontainer/verify.sh
   ```

To unmask, delete the line and repeat step 3.

What to know:

- **A mask prevents accidents; it does not keep secrets.** Claude can read `.git`,
  so `git show HEAD:levels/one.json` still shows anything committed.
- **Git in the VM reports masked files as deleted.** They are not. Say so in your
  `CLAUDE.md`, so that Claude does not try to fix it. Git in VS Code and on your
  machine is unaffected.
- **Be careful if you let Claude commit** (see below). `git add -A` or
  `git commit -a` in the VM would commit the deletion of every masked file. Have
  Claude add files by name, and check its commits for deletions.
- **Do not mask nested folders** such as `game/levels`. Claude can rename `game`,
  and the next start would then mask the old path and show the real files.
- **Only folders can be masked this way**, not single files.

To let Claude read a folder but not change it, use a read-only mount instead,
under `volumes` in the `claude` service. Git then behaves normally:

```yaml
      - type: bind
        source: ../levels
        target: /workspace/levels
        read_only: true
        bind: { create_host_path: false }
```

Top level only applies here too, and matters more: if Claude replaced a parent
folder with a symlink, Docker could mount a folder from outside the repository.

## What is installed

Both the editor container and Claude's VM have git, curl, jq, ripgrep, Python 3,
Node.js, `tsc` and esbuild. The VM also has Playwright with headless Chromium.

Neither has npm. Claude still has `curl`, so what really stops it fetching
packages is the proxy: keep the registries in `proxy/allow-claude.txt` commented
out.

Scripts outside a project's own `node_modules` must use `require("playwright")`;
Node.js ignores the global folder for `import`. To check that Chromium starts:

```
docker compose -f .devcontainer/docker-compose.yml exec claude vm node -e 'require("playwright").chromium.launch().then(b=>{console.log("ok",b.version());return b.close()})'
```

## Everyday changes

| To do this | Change this |
| --- | --- |
| Allow Claude another domain | `proxy/allow-claude.txt`, then restart `proxy-claude` |
| See what Claude connected to | `docker compose -f .devcontainer/docker-compose.yml logs -f proxy-claude` |
| Add a language or tool | the first `apt-get install` list in `Dockerfile` (for both), or the one in the `claude-guest` stage (Claude only), then rebuild |
| Hide a folder from Claude | see "How to mask folders in the repository" |
| Change the Node.js tools | the `js-tools` stage in `Dockerfile`. A new package also needs its own `COPY` line in the `claude-guest` stage |
| Rebuild Claude's container, keeping its login and history | `docker compose -f .devcontainer/docker-compose.yml up -d --build --no-deps claude` |
| Let Claude commit | `read_only: false` on the `.git` mount. Claude can then plant git hooks, which run if you use git on your machine |
| Update the VM's kernel and QEMU | `docker compose -f .devcontainer/docker-compose.yml build --pull --no-cache claude`, then `up -d claude`. Do this now and then for security fixes |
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

- **Rootless Docker** (Linux): an escape lands as your user, not root.
- **A separate VM for everything**: run Docker and VS Code inside one. This is the
  only option here that also contains an attack through VS Code itself. Claude's
  VM then needs nested virtualization.