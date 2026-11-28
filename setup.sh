#!/usr/bin/env bash
set -euo pipefail

readonly RAW_BASE_URL="https://raw.githubusercontent.com/nervouna/agent-instructions/main"
readonly SUPPORTED_AGENTS="claude-code codex opencode pi antigravity"
readonly CHAT_CLIENTS="chatgpt claude-chat gemini"

WORK_DIR=""

usage() {
  cat <<'EOF'
Usage: setup.sh [--check] [--agent NAME]...

Install the global instruction file of every coding agent found on this
machine, or only of the agents named with --agent. With --check, compare
the installed files with main and show the differences without writing.

Agents: claude-code, codex, opencode, pi, antigravity
EOF
}

die() {
  printf 'setup.sh: %s\n' "$*" >&2
  exit 1
}

warn() {
  printf 'warning: %s\n' "$*" >&2
}

report() {
  printf '%-12s %-10s %s\n' "$1" "$2" "$3"
}

is_listed() {
  case " $2 " in
    *" $1 "*) return 0 ;;
    *) return 1 ;;
  esac
}

source_file() {
  case "$1" in
    claude-code) echo "claude-code/fable-5-2.md" ;;
    codex) echo "codex/gpt-6-2.md" ;;
    opencode) echo "opencode/all-models.md" ;;
    pi) echo "pi/all-models.md" ;;
    antigravity) echo "antigravity/gemini-4.md" ;;
  esac
}

command_name() {
  case "$1" in
    claude-code) echo "claude" ;;
    antigravity) echo "agy" ;;
    *) echo "$1" ;;
  esac
}

target_name() {
  case "$1" in
    claude-code) echo "CLAUDE.md" ;;
    antigravity) echo "GEMINI.md" ;;
    *) echo "AGENTS.md" ;;
  esac
}

opencode_config_dir() {
  local reported=""
  if command -v opencode >/dev/null 2>&1; then
    reported=$(opencode debug paths config </dev/null 2>/dev/null || true)
  fi
  case "$reported" in
    /*) echo "$reported" ;;
    *) echo "${XDG_CONFIG_HOME:-$HOME/.config}/opencode" ;;
  esac
}

config_dir() {
  case "$1" in
    claude-code) echo "${CLAUDE_CONFIG_DIR:-$HOME/.claude}" ;;
    codex) echo "${CODEX_HOME:-$HOME/.codex}" ;;
    opencode) opencode_config_dir ;;
    pi) echo "${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}" ;;
    antigravity) echo "$HOME/.gemini" ;;
  esac
}

data_dirs() {
  case "$1" in
    antigravity)
      printf '%s\n' \
        "$HOME/.gemini/config" \
        "$HOME/.gemini/antigravity" \
        "$HOME/.gemini/antigravity-cli" \
        "$HOME/.gemini/antigravity-ide" \
        "/Applications/Antigravity.app"
      ;;
    *) config_dir "$1" ;;
  esac
}

is_installed() {
  local agent=$1
  local dir
  if command -v "$(command_name "$agent")" >/dev/null 2>&1; then
    return 0
  fi
  while IFS= read -r dir; do
    if [ -d "$dir" ]; then
      return 0
    fi
  done < <(data_dirs "$agent")
  return 1
}

warn_about_other_rule_files() {
  local agent=$1
  local dir=$2
  local file
  case "$agent" in
    codex)
      if [ -s "$dir/AGENTS.override.md" ]; then
        warn "$dir/AGENTS.override.md is not empty, so Codex reads it instead of AGENTS.md"
      fi
      ;;
    pi)
      if [ -e "$dir/AGENTS.override.md" ]; then
        warn "$dir/AGENTS.override.md exists, so Pi reads it instead of AGENTS.md"
      fi
      ;;
    antigravity)
      for file in "$dir/AGENTS.md" "$dir/config/AGENTS.md" "$dir/config/GEMINI.md"; do
        if [ -e "$file" ]; then
          warn "$file is also loaded by Antigravity as a global rule"
        fi
      done
      ;;
  esac
}

back_up() {
  local target=$1
  local backup
  backup=$(mktemp "$target.backup.XXXXXX") || return 1
  if ! cp -p "$target" "$backup"; then
    rm -f "$backup"
    return 1
  fi
  echo "$backup"
}

restore_backup() {
  local agent=$1
  local target=$2
  local backup=$3
  if [ -z "$backup" ]; then
    report "$agent" "failed" "$target"
    return
  fi
  if cp -p "$backup" "$target" && cmp -s "$backup" "$target"; then
    rm -f "$backup"
    report "$agent" "failed" "$target (previous file restored)"
    return
  fi
  report "$agent" "failed" "$target (previous file kept at $backup)"
}

download() {
  local agent=$1
  local source=$2
  local downloaded=$3
  if ! curl -fsSL --retry 2 --max-time 30 -o "$downloaded" "$RAW_BASE_URL/$source"; then
    report "$agent" "failed" "could not download $source"
    return 1
  fi
  if [ ! -s "$downloaded" ]; then
    report "$agent" "failed" "downloaded $source is empty"
    return 1
  fi
}

check_agent() {
  local agent=$1
  local dir=$2
  local target=$3
  local downloaded=$4
  if [ ! -e "$target" ]; then
    report "$agent" "missing" "$target"
    return 1
  fi
  if cmp -s "$downloaded" "$target"; then
    report "$agent" "current" "$target"
    warn_about_other_rule_files "$agent" "$dir"
    return 0
  fi
  report "$agent" "outdated" "$target"
  diff -u "$target" "$downloaded" || true
  warn_about_other_rule_files "$agent" "$dir"
  return 1
}

install_agent() {
  local agent=$1
  local dir=$2
  local target=$3
  local downloaded=$4
  local backup status

  if [ -f "$target" ] && cmp -s "$downloaded" "$target"; then
    report "$agent" "unchanged" "$target"
    warn_about_other_rule_files "$agent" "$dir"
    return 0
  fi

  if ! mkdir -p "$dir"; then
    report "$agent" "failed" "could not create $dir"
    return 1
  fi

  backup=""
  status="installed"
  if [ -e "$target" ]; then
    status="updated"
    if ! backup=$(back_up "$target"); then
      report "$agent" "failed" "could not back up $target"
      return 1
    fi
  fi

  if cp "$downloaded" "$target" && cmp -s "$downloaded" "$target"; then
    if [ -n "$backup" ]; then
      rm -f "$backup"
    fi
    report "$agent" "$status" "$target"
    warn_about_other_rule_files "$agent" "$dir"
    return 0
  fi

  restore_backup "$agent" "$target" "$backup"
  return 1
}

process_agent() {
  local mode=$1
  local agent=$2
  local source dir target downloaded
  source=$(source_file "$agent")
  dir=$(config_dir "$agent")
  target="$dir/$(target_name "$agent")"
  downloaded="$WORK_DIR/$source"

  mkdir -p "$(dirname "$downloaded")"
  if ! download "$agent" "$source" "$downloaded"; then
    return 1
  fi
  if [ "$mode" = "check" ]; then
    check_agent "$agent" "$dir" "$target" "$downloaded"
    return
  fi
  install_agent "$agent" "$dir" "$target" "$downloaded"
}

check_agent_name() {
  if is_listed "$1" "$SUPPORTED_AGENTS"; then
    return
  fi
  if is_listed "$1" "$CHAT_CLIENTS"; then
    die "$1 is a chat client with no file on disk; paste $1/<model-slug>.md into it by hand"
  fi
  die "unknown agent: $1 (supported: $SUPPORTED_AGENTS)"
}

detect_agents() {
  local agent
  local found=""
  for agent in $SUPPORTED_AGENTS; do
    if is_installed "$agent"; then
      found="$found $agent"
    fi
  done
  echo "$found"
}

main() {
  local mode="install"
  local requested=""
  local agents agent
  local failures=0

  while [ $# -gt 0 ]; do
    case "$1" in
      --agent)
        if [ $# -lt 2 ]; then
          die "--agent needs a name"
        fi
        check_agent_name "$2"
        requested="$requested $2"
        shift 2
        ;;
      --check)
        mode="check"
        shift
        ;;
      -h | --help)
        usage
        exit 0
        ;;
      *)
        usage >&2
        exit 2
        ;;
    esac
  done

  command -v curl >/dev/null 2>&1 || die "curl is required"

  agents=$requested
  if [ -z "$agents" ]; then
    agents=$(detect_agents)
  fi
  if [ -z "$agents" ]; then
    die "no supported agent found; name one with --agent"
  fi

  WORK_DIR=$(mktemp -d "${TMPDIR:-/tmp}/agent-instructions.XXXXXX")
  trap 'rm -rf "$WORK_DIR"' EXIT

  for agent in $agents; do
    if ! process_agent "$mode" "$agent"; then
      failures=$((failures + 1))
    fi
  done

  if [ "$failures" -gt 0 ]; then
    exit 1
  fi
}

main "$@"
