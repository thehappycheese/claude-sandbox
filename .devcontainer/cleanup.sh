#!/bin/sh
# Deletes everything Docker holds for this sandbox. Run it on your machine:
#   sh .devcontainer/cleanup.sh
# Finds the sandbox by the name in .devcontainer/.env, and asks before deleting.
# Your repository files, including .env, are not touched.
set -eu
cd "$(dirname "$0")"

[ -f .env ] || { echo "No .devcontainer/.env, so the sandbox name is unknown. Nothing deleted." >&2; exit 1; }
name="$(sed -n 's/^SANDBOX_NAME=//p' .env | tr -d '\r' | tail -n 1)"
case "$name" in
  ''|[!a-z0-9]*|*[!a-z0-9_-]*) echo "SANDBOX_NAME in .env is missing or not valid. Nothing deleted." >&2; exit 1 ;;
esac
docker info >/dev/null 2>&1 || { echo "Cannot reach Docker. Is it running?" >&2; exit 1; }

# Compose labels everything it creates, so this matches the exact name only.
label="label=com.docker.compose.project=$name"

find_containers() { docker ps -aq --filter "$label"; }
find_volumes()    { docker volume ls -q --filter "$label"; }
find_networks()   { docker network ls -q --filter "$label"; }
# Images by tag, or by ID for old builds that have lost their tag.
find_images() {
  docker image ls --filter "$label" --format '{{.Repository}}:{{.Tag}} {{.ID}}' |
    while read -r tag id; do
      case "$tag" in *'<none>'*) echo "$id" ;; *) echo "$tag" ;; esac
    done | sort -u
}

containers="$(find_containers)"
volumes="$(find_volumes)"
networks="$(find_networks)"
images="$(find_images)"

if [ -z "$containers$volumes$networks$images" ]; then
  echo "Docker holds nothing for the sandbox '$name'."
  exit 0
fi

indent() { sed 's/^/  /'; }
echo "This will permanently delete the Docker data of the sandbox '$name':"
if [ -n "$containers" ]; then
  echo; echo "Containers (running ones are stopped, ending any Claude session in them):"
  docker ps -a --filter "$label" --format '{{.Names}}  ({{.Status}})' | indent
  echo "  Created from:"
  docker ps -a --filter "$label" --format '{{.Label "com.docker.compose.project.working_dir"}}' | sort -u | sed 's/^/    /'
fi
if [ -n "$volumes" ]; then
  echo; echo "Volumes (CLAUDE'S LOGIN AND SESSION HISTORY. This cannot be undone):"
  echo "$volumes" | indent
fi
if [ -n "$networks" ]; then
  echo; echo "Networks:"
  docker network ls --filter "$label" --format '{{.Name}}' | indent
fi
if [ -n "$images" ]; then
  echo; echo "Images (rebuilt the next time you start the sandbox):"
  echo "$images" | indent
fi
echo
echo "Not deleted: your repository files and .env, and things other projects may"
echo "share (base images, Docker's build cache, VS Code's 'vscode' volume)."
echo
printf "Type the sandbox name (%s) to delete all of this: " "$name"
read -r answer || answer=""
answer="$(printf '%s' "$answer" | tr -d '\r')"
[ "$answer" = "$name" ] || { echo; echo "Cancelled. Nothing deleted."; exit 1; }

# Unquoted on purpose: one argument per name, and none contains spaces.
failed=0
echo
[ -z "$containers" ] || docker rm -f $containers >/dev/null || failed=1
[ -z "$volumes" ]    || docker volume rm $volumes >/dev/null || failed=1
[ -z "$networks" ]   || docker network rm $networks >/dev/null || failed=1
[ -z "$images" ]     || docker image rm $images >/dev/null || failed=1

left="$(find_containers; find_volumes; find_networks; find_images)"
if [ "$failed" -ne 0 ] || [ -n "$left" ]; then
  echo "Some items could not be deleted. See the errors above, then run this again." >&2
  exit 1
fi
echo "Done. To start again, reopen the folder in VS Code."