#!/bin/bash
# Usage: runner.sh register|run|unregister
set -euo pipefail

BASE="$RUNNER_TEMP/github-runner"

die() { echo "::error::$*"; exit 1; }

# Prints a short-lived registration/remove token.
api_token() {
  local path="${URL#https://github.com/}"
  path="${path%/}"
  case "$path" in
    */*) path="repos/$path" ;;
    *) path="orgs/$path" ;;
  esac
  gh api -X POST "$path/actions/runners/$1-token" --jq .token
}

# running <dir> <Listener|Worker>
running() { pgrep -f "$1/bin[^/]*/Runner\.$2" >/dev/null; }
stop() { pkill -TERM -f "$1/bin[^/]*/Runner\.Listener" || true; }

# Hide the outer job from the inner runners, otherwise its GITHUB_*/RUNNER_* leak into their jobs.
clean_env() {
  local v
  for v in $(compgen -e); do
    case "$v" in
      RUNNER_TOOL_CACHE | RUNNER_TRACKING_ID) ;;
      GITHUB_* | ACTIONS_* | RUNNER_* | INPUT_* | GH_TOKEN) unset "$v" ;;
    esac
  done
}

register() {
  [[ "$URL" =~ ^https://github\.com/[A-Za-z0-9_.-]+(/[A-Za-z0-9_.-]+)?/?$ ]] || die "Invalid url: $URL"
  [[ "$CONCURRENT" =~ ^[1-9][0-9]*$ ]] || die "Invalid concurrent: $CONCURRENT"
  [[ "$TIMEOUT" =~ ^[1-9][0-9]*$ ]] || die "Invalid timeout: $TIMEOUT"
  [[ -n "$GH_TOKEN" ]] || die "token is empty"

  local arch token i dir
  case "$(uname -s)-$(uname -m)" in
    Linux-x86_64) arch=x64 ;;
    Linux-aarch64) arch=arm64 ;;
    *) die "Only Linux x64/arm64 is supported" ;;
  esac

  token=$(api_token registration) || die "Cannot get registration token, check the PAT permissions"
  echo "::add-mask::$token"

  mkdir -p "$BASE"
  gh release download -R actions/runner -p "actions-runner-linux-$arch-[0-9]*.tar.gz" -O "$BASE.tar.gz" --clobber

  clean_env
  for ((i = 1; i <= CONCURRENT; i++)); do
    dir="$BASE/$i"
    mkdir -p "$dir"
    tar xzf "$BASE.tar.gz" -C "$dir"
    "$dir/config.sh" --unattended --replace --url "$URL" --token "$token" --name "$NAME-$i" --labels "$LABELS"
  done
}

run() {
  clean_env
  local dir alive deadline=$((SECONDS + TIMEOUT))
  for dir in "$BASE"/*/; do
    dir="${dir%/}"
    "$dir/run.sh" 2>&1 | sed -u "s/^/[${dir##*/}] /" &
  done
  sleep 10

  while :; do
    alive=0
    for dir in "$BASE"/*/; do
      dir="${dir%/}"
      running "$dir" Listener || continue
      alive=1
      if ((SECONDS >= deadline)) && ! running "$dir" Worker; then stop "$dir"; fi
    done
    ((alive)) || break
    sleep 5
  done
  ((SECONDS >= deadline)) || die "All runners exited before the timeout"
}

unregister() {
  [[ -d "$BASE" ]] || exit 0
  local token dir failed=0
  for dir in "$BASE"/*/; do stop "${dir%/}"; done
  for _ in {1..30}; do running "$BASE/[0-9]+" Listener || break; sleep 1; done

  token=$(api_token remove) || die "Cannot get remove token"
  echo "::add-mask::$token"
  clean_env
  for dir in "$BASE"/*/; do
    [[ -f "$dir/.runner" ]] || continue
    "${dir%/}/config.sh" remove --token "$token" || failed=1
  done
  ((!failed)) || die "Some runners could not be removed"
  rm -rf "$BASE" "$BASE.tar.gz"
}

case "${1:-}" in
  register | run | unregister) "$1" ;;
  *) die "Usage: runner.sh register|run|unregister" ;;
esac
