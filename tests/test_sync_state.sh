#!/usr/bin/env bash
#
# Test de bout en bout de home/hooks/sync-state.sh.
#
#   ./tests/test_sync_state.sh
#
# Simule deux machines partageant un dépôt distant, et vérifie que la mémoire écrite
# sur l'une arrive sur l'autre — dans les deux sens, y compris quand les deux ont
# écrit avant de se synchroniser.

set -uo pipefail

SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/home/hooks/sync-state.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

failures=0
check() {
  if [ "$2" = "$3" ]; then
    printf 'ok    %s\n' "$1"
  else
    printf 'ÉCHEC %s\n        attendu : %s\n        obtenu  : %s\n' "$1" "$3" "$2"
    failures=$((failures + 1))
  fi
}

# Dépôt distant partagé par les deux machines.
REMOTE="$TMP/remote.git"
git init --quiet --bare -b main "$REMOTE"

# Chaque machine a son propre CLAUDE_CONFIG_DIR.
setup_machine() {
  local dir="$TMP/$1"
  mkdir -p "$dir/projects"
  printf '%s' "$dir"
}

run_on() { # run_on <machine> <args...>
  local dir="$TMP/$1"; shift
  CLAUDE_CONFIG_DIR="$dir" CLAUDE_KIT_STATE_REPO="$dir/state-sync" \
    bash "$SCRIPT" "$@" 2>/dev/null
}

write_memory() { # write_memory <machine> <projet> <fichier> <contenu>
  local dir="$TMP/$1/projects/$2/memory"
  mkdir -p "$dir"
  printf '%s\n' "$4" >"$dir/$3"
}

read_memory() { # read_memory <machine> <projet> <fichier>
  cat "$TMP/$1/projects/$2/memory/$3" 2>/dev/null || printf 'ABSENT'
}

A="$(setup_machine mac)"
B="$(setup_machine windows)"

echo "--- une machine non configurée ne doit rien faire, sans erreur ---"
write_memory mac projet-alpha MEMORY.md "note du mac"
run_on mac sync
check "sync sans init : sortie 0" "$?" "0"
check "sync sans init : rien de créé" "$([ -d "$A/state-sync" ] && echo créé || echo rien)" "rien"

echo
echo "--- machine neuve : projects/ n'existe pas encore ---"
mkdir -p "$TMP/neuve"
rm -rf "$TMP/neuve/projects"
CLAUDE_CONFIG_DIR="$TMP/neuve" CLAUDE_KIT_STATE_REPO="$TMP/neuve/state-sync" \
  bash "$SCRIPT" init "$REMOTE" >/dev/null 2>&1
err="$(CLAUDE_CONFIG_DIR="$TMP/neuve" CLAUDE_KIT_STATE_REPO="$TMP/neuve/state-sync" \
  bash "$SCRIPT" sync 2>&1 >/dev/null)"
check "sync sans projects/ : sortie 0" "$?" "0"
check "sync sans projects/ : aucune erreur du shell" \
  "$(printf '%s' "$err" | grep -ci 'integer\|unary\|expression')" "0"

echo
echo "--- machine A : init puis premier envoi ---"
run_on mac init "$REMOTE"
run_on mac sync
check "A a poussé sur le distant" \
  "$(git -C "$REMOTE" ls-tree -r --name-only main 2>/dev/null | grep -c 'projet-alpha/memory/MEMORY.md')" "1"

echo
echo "--- machine B : init sur le même distant, doit recevoir la mémoire de A ---"
run_on windows init "$REMOTE"
run_on windows sync
check "B reçoit le fichier de A" "$(read_memory windows projet-alpha MEMORY.md)" "note du mac"

echo
echo "--- B écrit à son tour, A doit le voir ---"
write_memory windows projet-beta MEMORY.md "note du pc fixe"
run_on windows sync
run_on mac sync
check "A reçoit le nouveau projet de B" "$(read_memory mac projet-beta MEMORY.md)" "note du pc fixe"
check "A garde son propre fichier"     "$(read_memory mac projet-alpha MEMORY.md)" "note du mac"

echo
echo "--- écritures concurrentes sur le même fichier : rien ne doit être perdu ---"
write_memory mac     projet-alpha MEMORY.md "ligne du mac"
write_memory windows projet-alpha MEMORY.md "ligne du pc fixe"
run_on mac sync
run_on windows sync
run_on mac sync
merged="$(read_memory mac projet-alpha MEMORY.md)"
check "les deux lignes survivent (merge=union)" \
  "$(printf '%s' "$merged" | grep -c 'ligne du')" "2"

echo
echo "--- distant injoignable : la session ne doit pas casser ---"
git -C "$A/state-sync" remote set-url origin "$TMP/nexiste-pas.git"
write_memory mac projet-gamma MEMORY.md "hors ligne"
run_on mac sync
check "sync hors ligne : sortie 0" "$?" "0"
check "le travail local est commité quand même" \
  "$(git -C "$A/state-sync" log --oneline -1 --name-only 2>/dev/null | grep -c 'projet-gamma')" "1"

echo
echo "--- transcripts : exclus par défaut, inclus sur demande ---"
mkdir -p "$A/projects/projet-alpha"
printf '{"x":1}\n' >"$A/projects/projet-alpha/session.jsonl"
git -C "$A/state-sync" remote set-url origin "$REMOTE"
run_on mac sync
check "transcript exclu par défaut" \
  "$([ -f "$A/state-sync/projects/projet-alpha/session.jsonl" ] && echo présent || echo absent)" "absent"
CLAUDE_CONFIG_DIR="$A" CLAUDE_KIT_STATE_REPO="$A/state-sync" CLAUDE_KIT_SYNC_TRANSCRIPTS=1 \
  bash "$SCRIPT" sync >/dev/null 2>&1
check "transcript inclus avec l'opt-in" \
  "$([ -f "$A/state-sync/projects/projet-alpha/session.jsonl" ] && echo présent || echo absent)" "présent"

echo
if [ "$failures" -gt 0 ]; then
  echo "$failures ÉCHEC(S)"
  exit 1
fi
echo "tous les cas passés."
