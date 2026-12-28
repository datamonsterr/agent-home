#!/usr/bin/env bash
# Provision an isolated Debian 13 machine twice using the real public installers.
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
tmp_base=${TMPDIR:-$HOME/.cache/tmp}
sandbox=$(mktemp -d "$tmp_base/agent-home-one.XXXXXXXX")
name=agent-home-one-${sandbox##*.}
name=${name,,}
image=$name:debian13
started=$SECONDS
container_created=0
image_created=0
cleanup() {
  if [ "$container_created" = 1 ]; then docker rm -f "$name" >/dev/null; fi
  if [ "$image_created" = 1 ]; then docker image rm "$image" >/dev/null; fi
  rm -rf -- "$sandbox"
}
trap cleanup EXIT

# No bind mounts into the host home or its cgroups. This VM-like container has
# its own PID, network and cgroup namespaces and only receives fixture files.
cat >"$sandbox/Dockerfile" <<'DOCKER'
FROM debian:13-slim
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      systemd dbus libpam-systemd ca-certificates git \
    && rm -rf /var/lib/apt/lists/*
ENV container=docker
STOPSIGNAL SIGRTMIN+3
CMD ["/sbin/init"]
DOCKER
docker build --tag "$image" "$sandbox"
image_created=1
docker run --detach --privileged --cgroupns private --tmpfs /run --tmpfs /run/lock \
  --name "$name" "$image" >/dev/null
container_created=1

for (( attempt=0; attempt<30; attempt++ )); do
  if docker exec "$name" systemctl is-active --quiet systemd-logind; then break; fi
  sleep 1
done
docker exec "$name" systemctl is-active --quiet systemd-logind

docker exec "$name" mkdir -p /replication/agent-home /replication/dotfiles
# Transport tracked worktree files, including edits, without exposing Git config,
# ignored files or credentials. Recreate just the main branch inside the container.
git -C "$root" ls-files -z -c | (cd "$root" && tar -cf - --null -T -) |
  docker exec -i "$name" tar -xf - -C /replication/agent-home
if [ -n "${DOTFILES_REPO:-}" ]; then
  git -C "$DOTFILES_REPO" archive main |
    docker exec -i "$name" tar -xf - -C /replication/dotfiles
fi

docker exec -i "$name" bash -seu -o pipefail -- "${DOTFILES_REPO:+real}" <<'CONTAINER'
if [ -z "$1" ]; then
  cat >/replication/dotfiles/install.sh <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
[[ "$EUID:$AGENT_USER:$NON_INTERACTIVE:$ENABLE_WARP_PROXY:$*" == '0:agent:1:0:--profile headless' ]]
STUB
fi
for repo in /replication/{agent-home,dotfiles}; do
  git -C "$repo" init --quiet --initial-branch=main
  git -C "$repo" add .
  git -C "$repo" -c user.name=Fixture -c user.email=fixture commit --quiet -m snapshot
  git config --system --add safe.directory "$repo"
done

cat >/usr/local/bin/tailscale <<'STUB'
#!/usr/bin/env bash
set -eu
case "$1" in
  status) printf '{"BackendState":"Running"}\n' ;;
  *) exit 2 ;;
esac
STUB
cat >/etc/systemd/system/tailscaled.service <<'UNIT'
[Service]
Type=oneshot
ExecStart=/bin/true
RemainAfterExit=yes
[Install]
WantedBy=multi-user.target
UNIT
cat >/usr/local/bin/gh <<'STUB'
#!/usr/bin/env bash
set -eu
case "$*" in
  'auth status'|'auth setup-git'|--version) printf 'gh fixture\n' ;;
  *) exit 2 ;;
esac
STUB
chmod +x /usr/local/bin/{gh,tailscale}

printf '# Managed by the replication test\n' >/replication/agent.env
export AGENT_HOME_REPO=/replication/agent-home DOTFILES_REPO=/replication/dotfiles
export AGENT_ENV_FILE=/replication/agent.env
bootstrap() {
  local started=$SECONDS status=0
  bash -s -- --profile headless </replication/agent-home/bootstrap.sh || status=$?
  printf 'Bootstrap run %s took %ss (exit %s)\n' "$1" "$((SECONDS - started))" "$status"
  return "$status"
}
bootstrap 1

run_as_agent() {
  local runtime=/run/user/$(id -u agent)
  sudo -Hu agent env -C /home/agent "PATH=/home/agent/.local/bin:/home/agent/.local/share/mise/shims:$PATH" \
    XDG_RUNTIME_DIR="$runtime" DBUS_SESSION_BUS_ADDRESS="unix:path=$runtime/bus" "$@"
}
home=/home/agent
for tool in claude codex agy opencode node pnpm uv gh goat2; do
  run_as_agent "$tool" --version >/dev/null
done
run_as_agent goat2 --help
run_as_agent goat2 connect join --help
run_as_agent systemctl --user is-active --quiet goat2-host.service
while IFS= read -r skill; do
  test -L "$home/.goat2/skills/$skill"
  test -f "$home/.goat2/skills/$skill/SKILL.md"
done < <(jq -r '.core[]' "$home/agent-home/skills/manifest.json")
test "$(stat -c '%a %U' "$home/agent-home/.env")" = '600 agent'
cmp /replication/agent.env "$home/agent-home/.env"

verify=$(run_as_agent "$home/agent-home/setup.sh" --verify 2>&1)
printf '%s\n' "$verify"
for check in 'goat2-host.service active' 'GOAT core skills' 'skill library index' \
  'mem-guard.service enabled and active' 'cargo-target-prune.timer enabled and active' 'disk-clean.timer enabled and active'; do
  grep -Fq "ok $check" <<<"$verify"
done
for tool in claude codex agy opencode node pnpm uv gh goat2; do
  grep -Fq "ok $tool executable" <<<"$verify"
done

snapshot() {
  for repo in agent-home dotfiles; do run_as_agent git -C "$home/$repo" rev-parse HEAD; done
  run_as_agent systemctl --user show goat2-host.service --property=InvocationID --value
  find "$home"/{.claude,.codex,.config,.gemini,.goat2/skills,.local/bin,.local/share/skill-library} \
    \( -type f -o -type l \) -printf '%p %T@ %l\n' | sort
  stat -c '%a %U %i %Y' "$home/agent-home/.env"
}
snapshot >/replication/before
printf '# The rerun must keep the installed copy\n' >/replication/agent.env
bootstrap 2
snapshot >/replication/after
diff -u /replication/{before,after}
run_as_agent systemctl --user is-active --quiet goat2-host.service
CONTAINER

printf 'Debian 13 replication passed in %ss total.\n' "$((SECONDS - started))"
