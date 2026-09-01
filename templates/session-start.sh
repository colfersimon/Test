#!/usr/bin/env bash
#
# Gabarit de hook SessionStart — prépare un dépôt pour les sessions Claude Code sur le web.
#
# Une session web démarre dans un conteneur neuf : dépendances absentes, outils non
# installés. Sans ce hook, Claude découvre que `npm test` ne marche pas au moment où il
# essaie de l'utiliser. Avec, l'environnement est prêt avant le premier tour.
#
# Installation, dans le dépôt concerné :
#   mkdir -p .claude/hooks && cp templates/session-start.sh .claude/hooks/
#   chmod +x .claude/hooks/session-start.sh
#
# Puis dans .claude/settings.json :
#   { "hooks": { "SessionStart": [ { "hooks": [
#       { "type": "command",
#         "command": "\"$CLAUDE_PROJECT_DIR/.claude/hooks/session-start.sh\"",
#         "timeout": 300 } ] } ] } }
#
# Règles à respecter ici :
#   * sortir en 0 quoi qu'il arrive — un hook qui échoue bloque le démarrage ;
#   * être idempotent : le hook rejoue à chaque session, y compris après un /clear ;
#   * rester rapide, et sauter le travail déjà fait.

set -uo pipefail  # pas de -e : on veut décider nous-mêmes de chaque échec.

cd "${CLAUDE_PROJECT_DIR:-$(pwd)}" || exit 0

log() { printf '[session-start] %s\n' "$1" >&2; }

# --- Dépendances -------------------------------------------------------------
# Adapte au gestionnaire du projet, détecté depuis le lockfile.

if [ -f package-lock.json ] && [ ! -d node_modules ]; then
  log "npm ci…"
  npm ci --no-audit --no-fund >/dev/null 2>&1 || log "npm ci a échoué (on continue)"
elif [ -f pnpm-lock.yaml ] && [ ! -d node_modules ]; then
  log "pnpm install…"
  pnpm install --frozen-lockfile >/dev/null 2>&1 || log "pnpm install a échoué (on continue)"
elif [ -f uv.lock ] && [ ! -d .venv ]; then
  log "uv sync…"
  uv sync >/dev/null 2>&1 || log "uv sync a échoué (on continue)"
fi

# --- Contexte injecté dans la session ---------------------------------------
# `additionalContext` est ajouté au contexte de Claude au démarrage. Mets-y ce qui
# change d'une session à l'autre — l'état du dépôt, pas les conventions (celles-là
# vont dans CLAUDE.md, qui est déjà chargé).

BRANCH="$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo inconnue)"
DIRTY="$(git status --porcelain 2>/dev/null | wc -l | tr -d ' ')"

CONTEXT="Branche : $BRANCH. Fichiers modifiés non commités : $DIRTY."

# Le JSON doit être la seule chose sur stdout.
python3 - "$CONTEXT" <<'PY' 2>/dev/null || exit 0
import json, sys
print(json.dumps({
    "hookSpecificOutput": {
        "hookEventName": "SessionStart",
        "additionalContext": sys.argv[1],
    }
}))
PY

exit 0
