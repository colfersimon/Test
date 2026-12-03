#!/usr/bin/env bash
#
# Test de bout en bout de home/hooks/sync-state.sh.
#
#   ./tests/test_sync_state.sh
#
# Simule deux machines qui partagent un dépôt distant, avec le même projet rangé à
# des chemins DIFFÉRENTS sur chacune — exactement ce qui sépare un Mac d'un PC
# Windows. C'est ce cas qui faisait échouer la première version : elle copiait les
# dossiers mémoire tels quels, et deux chemins différents donnaient deux dossiers que
# Claude ne rapprochait jamais.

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

REMOTE="$TMP/remote.git"
git init --quiet --bare -b main "$REMOTE"

# Une machine = son propre HOME et son propre dossier de config Claude.
#
# Le HOME vierge n'est pas un détail : il n'a pas de `git config --global user.name`,
# comme un Git for Windows fraîchement installé. Une version antérieure ne passait
# d'identité qu'aux commits, si bien que toute fusion échouait sur une telle machine et
# que deux machines ayant écrit chacune de leur côté ne convergeaient jamais. Un test
# lancé avec le HOME du développeur, qui a une identité, ne le voyait pas.
on() { # on <machine> <commande...>
  local m="$1"; shift
  env -u CLAUDE_KIT_STATE_REPO HOME="$TMP/$m" CLAUDE_CONFIG_DIR="$TMP/$m/.claude" \
    bash "$SCRIPT" "$@"
}

# Crée un projet git, et la mémoire que Claude y aurait déjà accumulée.
# Affiche le dossier de cette mémoire locale.
#   project <machine> <chemin> <nom-du-dossier-claude | sanitize> <transcript 0|1> <MEMORY.md>
project() {
  local m="$1" root="$TMP/$1/$2" dirname="$3" transcript="$4" index="$5"
  mkdir -p "$root" && git -C "$root" init --quiet
  # « sanitize » : le nom que Claude Code dérive du chemin absolu.
  [ "$dirname" = sanitize ] && dirname=$(cd "$root" && pwd -P | sed 's/[^A-Za-z0-9]/-/g')
  local claude_dir="$TMP/$m/.claude/projects/$dirname"
  mkdir -p "$claude_dir/memory"
  printf '%s\n' "$index" >"$claude_dir/memory/MEMORY.md"
  [ "$transcript" = 1 ] && printf '{"type":"user","cwd":"%s"}\n' "$root" >"$claude_dir/session.jsonl"
  printf '%s' "$claude_dir/memory"
}

setting() { # valeur de autoMemoryDirectory dans un projet
  python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("autoMemoryDirectory",""))' \
    "$1/.claude/settings.local.json" 2>/dev/null
}

synced() { printf '%s' "$TMP/$1/.claude/state-sync/projects/$2/memory"; }

echo "--- machine non configurée ---"
on mac sync >/dev/null 2>&1
check "sync sans init : sortie 0" "$?" "0"
check "sync sans init : rien de créé" \
  "$([ -d "$TMP/mac/.claude/state-sync" ] && echo créé || echo rien)" "rien"
mkdir -p "$TMP/mac/vide"
on mac link poker "$TMP/mac/vide" >/dev/null 2>&1
check "link sans init : refusé" "$?" "1"

echo
echo "--- Mac : init, puis link d'un projet qui a déjà de la mémoire ---"
MAC_LOCAL=$(project mac "Users/simon/poker" sanitize 1 "- [jeu de mains](mains.md)")
printf 'notes mac\n' >"$MAC_LOCAL/mains.md"
printf 'version mac\n' >"$MAC_LOCAL/regles.md"
on mac init "$REMOTE" >/dev/null 2>&1
on mac link poker "$TMP/mac/Users/simon/poker" >/dev/null 2>&1
check "link : sortie 0" "$?" "0"
check "autoMemoryDirectory pointe vers le nom stable" \
  "$(setting "$TMP/mac/Users/simon/poker")" "~/.claude/state-sync/projects/poker/memory"
check "mémoire existante reprise" "$(cat "$(synced mac poker)/mains.md")" "notes mac"
check "settings.local.json exclu de git, localement" \
  "$(grep -c 'settings.local.json' "$TMP/mac/Users/simon/poker/.git/info/exclude")" "1"
check "poussé sur le distant" \
  "$(git -C "$REMOTE" ls-tree -r --name-only main | grep -c '^projects/poker/memory/MEMORY.md$')" "1"

echo
echo "--- PC : même projet, chemin DIFFÉRENT, mémoire à lui ---"
# Dossier Claude au nom sans rapport avec le chemin : seul le cwd du transcript le relie.
WIN_LOCAL=$(project win "C/Users/simon/poker" "C--Users-simon-poker" 1 "- [bankroll](bankroll.md)")
printf 'notes pc\n' >"$WIN_LOCAL/bankroll.md"
printf 'version pc\n' >"$WIN_LOCAL/regles.md"    # en conflit avec la version du Mac
on win init "$REMOTE" >/dev/null 2>&1
(cd "$TMP/win/C/Users/simon/poker" && on win link poker) >/dev/null 2>&1   # sans chemin : dossier courant
check "link depuis le dossier courant : sortie 0" "$?" "0"
idx="$(synced win poker)/MEMORY.md"
check "MEMORY.md fusionné : l'entrée du Mac y est" "$(grep -c 'jeu de mains' "$idx")" "1"
check "MEMORY.md fusionné : l'entrée du PC y est" "$(grep -c 'bankroll' "$idx")" "1"
check "fichier propre au PC repris" "$(cat "$(synced win poker)/bankroll.md")" "notes pc"
check "conflit : la version déjà synchronisée est gardée" \
  "$(cat "$(synced win poker)/regles.md")" "version mac"
check "conflit : la version locale est sauvegardée, pas perdue" \
  "$(cat "$TMP"/win/.claude/kit-backups/*/memory-poker/regles.md 2>/dev/null)" "version pc"

echo
echo "--- ce qui compte : ce que Claude apprend sur une machine arrive sur l'autre ---"
printf 'appris sur le pc\n' >"$(synced win poker)/nouveau.md"   # Claude écrit, côté PC
on win sync 2>/dev/null
on mac sync 2>/dev/null
check "écriture du PC visible sur le Mac, malgré des chemins différents" \
  "$(cat "$(synced mac poker)/nouveau.md" 2>/dev/null)" "appris sur le pc"
check "l'index du Mac connaît l'entrée du PC" \
  "$(grep -c 'bankroll' "$(synced mac poker)/MEMORY.md")" "1"

echo
echo "--- écritures concurrentes après liaison : rien ne se perd ---"
printf -- '- [ligne mac](a.md)\n' >>"$(synced mac poker)/MEMORY.md"
printf -- '- [ligne pc](b.md)\n'  >>"$(synced win poker)/MEMORY.md"
on mac sync 2>/dev/null; on win sync 2>/dev/null; on mac sync 2>/dev/null
check "les deux ajouts survivent (merge=union)" \
  "$(grep -c 'ligne mac\|ligne pc' "$(synced mac poker)/MEMORY.md")" "2"

echo
echo "--- noms : normalisés, donc identiques d'une machine à l'autre ---"
project mac "Users/simon/grand chantier" sanitize 0 "- [plan](plan.md)" >/dev/null
on mac link "Grand Chantier" "$TMP/mac/Users/simon/grand chantier" >/dev/null 2>&1
check "« Grand Chantier » devient grand-chantier" \
  "$(setting "$TMP/mac/Users/simon/grand chantier")" "~/.claude/state-sync/projects/grand-chantier/memory"
check "mémoire retrouvée sans transcript, par le nom du dossier" \
  "$(grep -c 'plan' "$(synced mac grand-chantier)/MEMORY.md")" "1"
mkdir -p "$TMP/mac/x" && git -C "$TMP/mac/x" init --quiet
on mac link ".." "$TMP/mac/x" >/dev/null 2>&1
check "nom « .. » refusé" "$?" "1"

echo
echo "--- réglage déjà posé par autre chose : on n'écrase pas ---"
mkdir -p "$TMP/mac/bosse/.claude" && git -C "$TMP/mac/bosse" init --quiet
printf '{"autoMemoryDirectory": "/ailleurs"}\n' >"$TMP/mac/bosse/.claude/settings.local.json"
on mac link bosse "$TMP/mac/bosse" >/dev/null 2>&1
check "link refusé" "$?" "1"
check "réglage existant intact" "$(setting "$TMP/mac/bosse")" "/ailleurs"
check "rien créé dans le dépôt" "$([ -d "$(synced mac bosse)" ] && echo créé || echo rien)" "rien"

echo
echo "--- relancer link ne change rien ---"
# Entre-temps, Claude a supprimé un souvenir devenu faux. L'ancienne mémoire locale, figée
# depuis la liaison, le contient encore : un second link ne doit pas le ressusciter.
rm "$(synced mac poker)/mains.md"
on mac link poker "$TMP/mac/Users/simon/poker" >/dev/null 2>&1
check "second link : sortie 0" "$?" "0"
check "un souvenir supprimé ne ressuscite pas" \
  "$([ -f "$(synced mac poker)/mains.md" ] && echo ressuscité || echo absent)" "absent"
check "exclude non dupliqué" \
  "$(grep -c 'settings.local.json' "$TMP/mac/Users/simon/poker/.git/info/exclude")" "1"
check "aucun conflit inventé" "$(ls "$TMP"/mac/.claude/kit-backups 2>/dev/null | wc -l | tr -d ' ')" "0"

echo
echo "--- unlink ---"
on mac unlink "$TMP/mac/Users/simon/poker" >/dev/null 2>&1
check "unlink : sortie 0" "$?" "0"
check "réglage retiré" "$(setting "$TMP/mac/Users/simon/poker")" ""
check "la mémoire reste dans le dépôt" \
  "$([ -f "$(synced mac poker)/MEMORY.md" ] && echo oui || echo non)" "oui"
on mac unlink "$TMP/mac/bosse" >/dev/null 2>&1
check "unlink refuse un réglage qu'il n'a pas posé" "$?" "1"
check "…et le laisse intact" "$(setting "$TMP/mac/bosse")" "/ailleurs"

echo
echo "--- settings.local.json suivi par git : avertissement ---"
mkdir -p "$TMP/mac/suivi/.claude" && git -C "$TMP/mac/suivi" init --quiet
printf '{}\n' >"$TMP/mac/suivi/.claude/settings.local.json"
git -C "$TMP/mac/suivi" add .claude/settings.local.json
out=$(on mac link suivi "$TMP/mac/suivi" 2>&1)
check "avertit que le fichier est suivi" "$(printf '%s' "$out" | grep -c 'suivi par git')" "1"

echo
echo "--- distant injoignable : la session ne casse pas ---"
git -C "$TMP/mac/.claude/state-sync" remote set-url origin "$TMP/nexiste-pas.git"
printf 'hors ligne\n' >"$(synced mac grand-chantier)/offline.md"
on mac sync 2>/dev/null
check "sync hors ligne : sortie 0" "$?" "0"
check "le travail local est commité quand même" \
  "$(git -C "$TMP/mac/.claude/state-sync" log -1 --name-only --format= | grep -c 'offline.md')" "1"

echo
if [ "$failures" -gt 0 ]; then
  echo "$failures ÉCHEC(S)"
  exit 1
fi
echo "tous les cas passés."
