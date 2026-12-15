#!/usr/bin/env bash
# Runs the EA model scripts. Never writes to the input .eap: it works on a copy and saves the
# result under a new name, refusing to overwrite an existing file.
#
#   ea.sh inspect   <model.eap> <work-dir>
#   ea.sh sync-db   <model.eap> <new-model.eap> <work-dir>
#   ea.sh set-names <model.eap> <new-model.eap> <names.tsv> <work-dir>
#
# Run from the project root (needs mvn, the JDK below and Enterprise Architect installed).
set -euo pipefail

SCRIPTS="$(cd "$(dirname "$0")" && pwd)"
# The project is compiled for Java 21; a JAVA_HOME from the environment may point to an older JDK
JAVA_HOME="${EA_JAVA_HOME:-/c/Program Files/Eclipse Adoptium/jdk-21.0.6.7-hotspot}"
export JAVA_HOME
# EA is a 32-bit program: its COM server and the Access ODBC driver need 32-bit PowerShell
PS32=/c/Windows/SysWOW64/WindowsPowerShell/v1.0/powershell.exe

ps() { local script="$1"; shift; timeout 600 "$PS32" -NoProfile -ExecutionPolicy Bypass -File "$(cygpath -w "$SCRIPTS/$script")" "$@"; }
win() { cygpath -w "$1"; }
fresh_target() { if [ -e "$1" ]; then echo "refusing to overwrite $1" >&2; exit 1; fi; }
ea_running() { tasklist //FI "IMAGENAME eq EA.exe" 2>/dev/null | grep -q EA.exe; }

cmd="${1:-}"; shift || true
case "$cmd" in
  inspect)
    model="$1"; work="$2"; mkdir -p "$work"
    ps inspect.ps1 "$(win "$model")" "$(win "$work/inspect.txt")"
    echo "written: $work/inspect.txt"
    ;;
  sync-db)
    model="$1"; target="$2"; work="$3"; mkdir -p "$work"; fresh_target "$target"
    mvn -q compile dependency:build-classpath -Dmdep.outputFile="$work/cp.txt" -Dmdep.includeScope=test
    "$JAVA_HOME/bin/java" -cp "target/classes;$(cat "$work/cp.txt")" "$SCRIPTS/Extract.java" "$work" 2>&1 \
      | grep -iv "INFO\|DEBUG\|^WARNING\|SLF4J" || true
    for t in tables columns constraints; do test -s "$work/$t.tsv" || { echo "extract failed: $t.tsv is empty" >&2; exit 1; }; done
    cp "$model" "$work/work.eap"
    ps sync.ps1 "$(win "$work/work.eap")" "$(win "$work")"
    cat "$work/sync.log"
    ps check.ps1 "$(win "$work/work.eap")" "$(win "$work")"
    cat "$work/check.txt"
    tail -1 "$work/check.txt" | grep -q '^OK' || { echo "check failed, nothing saved" >&2; exit 1; }
    cp "$work/work.eap" "$target"
    echo "saved: $target"
    ;;
  set-names)
    model="$1"; target="$2"; names="$3"; work="$4"; mkdir -p "$work"; fresh_target "$target"
    cp "$model" "$work/work.eap"
    ps set-names.ps1 "$(win "$work/work.eap")" "$(win "$names")" "$(win "$work/set-names.txt")"
    cat "$work/set-names.txt"
    cp "$work/work.eap" "$target"
    echo "saved: $target"
    ;;
  *)
    sed -n '2,9p' "$0"; exit 2
    ;;
esac
if ea_running; then echo "note: EA.exe is running (probably the user's window); scripts use their own EA process"; fi
