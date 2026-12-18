#!/bin/sh
# Installs the packages into the node_modules volume when package-lock.json is new or has changed, then runs the command.
set -eu

stamp=node_modules/.package-lock.sha256
wanted=$(sha256sum package-lock.json | cut -d' ' -f1)

if [ -f "$stamp" ] && [ "$(cat "$stamp")" = "$wanted" ]; then
  echo "Packages are up to date: skipping npm install."
else
  echo "package-lock.json is new or has changed: installing packages."
  # node_modules is a volume mount point, so it is emptied here: npm ci would try to remove the directory itself and fail.
  find node_modules -mindepth 1 -delete
  npm ci --no-audit --no-fund
  echo "$wanted" > "$stamp"
fi

# Astro records its running dev server in .astro/dev.json, which lives in the mounted source and so outlives the
# container. After a stop the new container would find a stale entry (and may even find its own PID there).
rm -f .astro/dev.json

exec "$@"
