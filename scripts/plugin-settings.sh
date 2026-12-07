#!/bin/bash
# Plugin settings reader for iDE.
#
# Reads the YAML frontmatter of .claude/<plugin>.local.md files so hooks,
# commands, and agents can read a single field without a YAML parser.
#
# Usage:
#   scripts/plugin-settings.sh list
#   scripts/plugin-settings.sh get <plugin> [field]
#   scripts/plugin-settings.sh enabled <plugin>
#   scripts/plugin-settings.sh validate <plugin>
#
# <plugin> is the plugin name (frontend-design) or a path to a .local.md file.
# "enabled" exits 0 only when the file exists and its enabled flag is true,
# so a hook can use it as a quick-exit guard.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SETTINGS_DIR="$ROOT_DIR/.claude"

die() { echo "error: $*" >&2; exit 1; }

usage() {
  sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'
}

resolve_file() {
  case "$1" in
    *.md) printf '%s\n' "$1" ;;
    *)   printf '%s/%s.local.md\n' "$SETTINGS_DIR" "$1" ;;
  esac
}

# Everything between the first and second --- marker.
frontmatter() {
  awk 'NR==1 && $0=="---" {fm=1; next} fm && $0=="---" {exit} fm {print}' "$1"
}

# One flat key, quotes stripped. Inline lists are returned verbatim.
field() {
  printf '%s\n' "$1" \
    | grep -m1 -E "^$2:" \
    | sed "s/^$2:[[:space:]]*//" \
    | sed 's/^"\(.*\)"$/\1/' \
    | sed "s/^'\(.*\)'$/\1/" || true
}

cmd="${1:-}"
if [ $# -gt 0 ]; then shift; fi

case "$cmd" in
  list)
    found=0
    for f in "$SETTINGS_DIR"/*.local.md; do
      [ -e "$f" ] || continue
      found=1
      name="$(basename "$f" .local.md)"
      state="$(field "$(frontmatter "$f")" enabled)"
      printf '%s\t%s\n' "$name" "${state:-unset}"
    done
    [ "$found" -eq 1 ] || echo "no plugin settings in $SETTINGS_DIR"
    ;;

  get)
    [ $# -ge 1 ] || die "plugin name required"
    file="$(resolve_file "$1")"
    [ -f "$file" ] || die "no settings file for '$1'"
    fm="$(frontmatter "$file")"
    [ -n "$fm" ] || die "no YAML frontmatter in $file"
    if [ $# -ge 2 ]; then
      value="$(field "$fm" "$2")"
      [ -n "$value" ] || die "field '$2' not found in $file"
      printf '%s\n' "$value"
    else
      printf '%s\n' "$fm"
    fi
    ;;

  enabled)
    [ $# -ge 1 ] || exit 1
    file="$(resolve_file "$1")"
    [ -f "$file" ] || exit 1
    [ "$(field "$(frontmatter "$file")" enabled)" = "true" ]
    ;;

  validate)
    [ $# -ge 1 ] || die "plugin name required"
    file="$(resolve_file "$1")"
    [ -f "$file" ] || die "not found: $file"
    fm="$(frontmatter "$file")"
    [ -n "$fm" ] || die "no YAML frontmatter in $file"

    keys="$(printf '%s\n' "$fm" | grep -c '^[a-z_][a-z0-9_]*:' || true)"
    [ "$keys" -gt 0 ] || die "frontmatter has no key: value pairs"

    bad=0
    for b in enabled strict_mode; do
      v="$(field "$fm" "$b")"
      if [ -n "$v" ] && [ "$v" != "true" ] && [ "$v" != "false" ]; then
        echo "warn: $b should be true or false, got '$v'" >&2
        bad=1
      fi
    done

    body="$(awk 'NR==1 && $0=="---" {fm=1; next} fm && $0=="---" {fm=0; body=1; next} body {print}' "$file")"
    [ -n "$body" ] || echo "warn: no markdown body" >&2

    echo "ok: $file"
    echo "  keys: $keys"
    printf '%s\n' "$fm" | grep '^[a-z_][a-z0-9_]*:' | cut -d: -f1 | tr '\n' ' ' | sed 's/ $//'
    echo
    [ "$bad" -eq 0 ]
    ;;

  -h|--help|help|"")
    usage
    ;;

  *)
    die "unknown command '$cmd'"
    ;;
esac
