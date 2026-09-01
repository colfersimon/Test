#!/usr/bin/env bash
#
# Fait converger la mémoire automatique de Claude entre plusieurs machines, via un
# dépôt git privé.
#
#   sync-state.sh init <url-du-dépôt>   configure la machine
#   sync-state.sh sync                  synchronise (appelé par les hooks)
#   sync-state.sh status                montre l'état sans rien changer
#
# Pourquoi ce script existe : la mémoire automatique (~/.claude/projects/<projet>/memory/)
# est machine-locale par conception. Rien dans Claude Code ne la partage entre machines.
#
# Une passe de `sync` fait, dans cet ordre : local → dépôt, commit, rebase sur le distant,
# dépôt → local, push. Les deux sens dans la même opération : c'est ce qui évite qu'un
# `pull` écrase un travail local pas encore poussé.
#
# Les conflits sur les fichiers .md sont résolus par `merge=union` (voir .gitattributes,
# posé par `init`) : les deux versions sont conservées. Ça duplique parfois une ligne,
# ça ne perd jamais rien — et Claude nettoie son index à la session suivante.
#
# Les transcripts de conversation (*.jsonl) ne sont PAS synchronisés par défaut : ils sont
# volumineux et contiennent le texte intégral de tes sessions. Pour les inclure :
#   export CLAUDE_KIT_SYNC_TRANSCRIPTS=1
#
# Le script ne bloque jamais une session : toute erreur devient un avertissement, et la
# sortie est toujours 0.

set -uo pipefail  # pas de -e : chaque échec est décidé au cas par cas.

CONFIG_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
STATE_REPO="${CLAUDE_KIT_STATE_REPO:-$CONFIG_DIR/state-sync}"
PROJECTS="$CONFIG_DIR/projects"
SYNC_TRANSCRIPTS="${CLAUDE_KIT_SYNC_TRANSCRIPTS:-0}"
MAX_TRANSCRIPT_KB="${CLAUDE_KIT_MAX_TRANSCRIPT_KB:-2048}"

log()  { printf '[sync-state] %s\n' "$1" >&2; }
warn() { printf '[sync-state] ! %s\n' "$1" >&2; }

git_repo() { git -C "$STATE_REPO" "$@"; }

# ------------------------------------------------------------------ init ----

cmd_init() {
  local url="${1:-}"
  [ -n "$url" ] || { warn "usage : sync-state.sh init <url-du-dépôt>"; return 1; }

  if [ -d "$STATE_REPO/.git" ]; then
    log "déjà configuré : $STATE_REPO"
    git_repo remote set-url origin "$url" || return 1
    log "origin pointe maintenant sur $url"
    return 0
  fi

  mkdir -p "$(dirname "$STATE_REPO")"
  if git clone --quiet "$url" "$STATE_REPO" 2>/dev/null; then
    log "dépôt cloné dans $STATE_REPO"
  else
    # Dépôt distant vide : clone impossible, on initialise localement.
    log "clone impossible (dépôt vide ?) — initialisation locale"
    mkdir -p "$STATE_REPO"
    # -b main explicitement : sans ça le nom dépend de init.defaultBranch, et deux
    # machines configurées différemment se retrouveraient sur des branches distinctes.
    git_repo init --quiet -b main || return 1
    git_repo remote add origin "$url" || return 1
  fi

  # merge=union sur les .md : un conflit garde les deux côtés au lieu d'échouer.
  local attrs="$STATE_REPO/.gitattributes"
  if [ ! -f "$attrs" ]; then
    printf '*.md merge=union\n*.jsonl -merge -diff\n' >"$attrs"
    git_repo add .gitattributes >/dev/null 2>&1
  fi
  mkdir -p "$STATE_REPO/projects"

  log "configuré. La synchro est automatique au démarrage et à la fin de chaque session."
}

# --------------------------------------------------------------- copies ----

# Copie les répertoires memory/ d'un arbre projects/ vers un autre.
copy_memory() {
  local from="$1" to="$2" count=0
  # Toujours imprimer un nombre : l'appelant compare le résultat comme un entier, et
  # sur une machine neuve `projects/` n'existe pas encore.
  if [ ! -d "$from" ]; then printf '0'; return 0; fi

  local dir project
  for dir in "$from"/*/memory; do
    [ -d "$dir" ] || continue
    project=$(basename "$(dirname "$dir")")
    mkdir -p "$to/$project/memory"
    if cp -R "$dir/." "$to/$project/memory/" 2>/dev/null; then
      count=$((count + 1))
    else
      warn "copie impossible pour $project"
    fi
  done
  printf '%s' "$count"
}

# Transcripts : opt-in, et bornés en taille pour ne pas faire enfler le dépôt.
copy_transcripts() {
  local from="$1" to="$2" count=0
  if [ "$SYNC_TRANSCRIPTS" != "1" ] || [ ! -d "$from" ]; then printf '0'; return 0; fi

  local file project size_kb
  for file in "$from"/*/*.jsonl; do
    [ -f "$file" ] || continue
    size_kb=$(( $(wc -c <"$file") / 1024 ))
    if [ "$size_kb" -gt "$MAX_TRANSCRIPT_KB" ]; then
      warn "$(basename "$file") ignoré (${size_kb} Ko > ${MAX_TRANSCRIPT_KB} Ko)"
      continue
    fi
    project=$(basename "$(dirname "$file")")
    mkdir -p "$to/$project"
    cp "$file" "$to/$project/" 2>/dev/null && count=$((count + 1))
  done
  printf '%s' "$count"
}

# ------------------------------------------------------------------ sync ----

cmd_sync() {
  # Machine non configurée : rien à faire, et surtout pas d'erreur.
  [ -d "$STATE_REPO/.git" ] || return 0

  local sent
  sent=$(copy_memory "$PROJECTS" "$STATE_REPO/projects")
  copy_transcripts "$PROJECTS" "$STATE_REPO/projects" >/dev/null

  if [ -n "$(git_repo status --porcelain 2>/dev/null)" ]; then
    git_repo add -A >/dev/null 2>&1
    git_repo -c user.name="claude-kit" -c user.email="noreply@anthropic.com" \
      commit --quiet -m "sync from $(hostname -s 2>/dev/null || echo machine)" \
      >/dev/null 2>&1 || warn "commit impossible"
  fi

  # Un dépôt injoignable ne doit pas gêner : on garde le travail local commité.
  if ! git_repo fetch --quiet origin 2>/dev/null; then
    warn "distant injoignable — état local conservé, synchro au prochain démarrage"
    return 0
  fi

  local branch
  branch=$(git_repo symbolic-ref --short HEAD 2>/dev/null || echo main)

  if git_repo rev-parse --verify --quiet "origin/$branch" >/dev/null 2>&1; then
    if ! git_repo merge --quiet --no-edit "origin/$branch" >/dev/null 2>&1; then
      warn "fusion en conflit — résous-la dans $STATE_REPO"
      git_repo merge --abort >/dev/null 2>&1
      return 0
    fi
    # Ce que les autres machines ont écrit redescend maintenant en local.
    copy_memory "$STATE_REPO/projects" "$PROJECTS" >/dev/null
    [ "$SYNC_TRANSCRIPTS" = "1" ] && copy_transcripts "$STATE_REPO/projects" "$PROJECTS" >/dev/null
  fi

  git_repo push --quiet -u origin "$branch" >/dev/null 2>&1 \
    || warn "push impossible — réessai au prochain démarrage"

  [ "$sent" -gt 0 ] && log "$sent projet(s) synchronisé(s)"
  return 0
}

# ---------------------------------------------------------------- status ----

cmd_status() {
  if [ ! -d "$STATE_REPO/.git" ]; then
    log "non configuré. Lance : sync-state.sh init <url-du-dépôt-privé>"
    return 0
  fi
  log "dépôt      : $STATE_REPO"
  log "origin     : $(git_repo remote get-url origin 2>/dev/null || echo 'aucun')"
  log "transcripts: $([ "$SYNC_TRANSCRIPTS" = "1" ] && echo 'inclus' || echo 'exclus')"
  local n
  n=$(find "$STATE_REPO/projects" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | wc -l | tr -d ' ')
  log "projets    : $n"
  local pending
  pending=$(git_repo status --porcelain 2>/dev/null | wc -l | tr -d ' ')
  log "en attente : $pending fichier(s) non commité(s)"
}

# ------------------------------------------------------------------ main ----

case "${1:-sync}" in
  init)   shift; cmd_init "$@" ;;
  sync)   cmd_sync ;;
  status) cmd_status ;;
  *)      warn "commande inconnue : $1 (init | sync | status)" ;;
esac

exit 0
