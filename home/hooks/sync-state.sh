#!/usr/bin/env bash
#
# Fait converger la mémoire automatique de Claude entre plusieurs machines, via un
# dépôt git privé.
#
#   sync-state.sh init <url-du-dépôt>        configure la machine
#   sync-state.sh link <nom> [chemin]        synchronise un projet sous un nom stable
#   sync-state.sh unlink [chemin]            arrête de synchroniser un projet
#   sync-state.sh sync                       synchronise (appelé par les hooks)
#   sync-state.sh status                     montre l'état sans rien changer
#
# Pourquoi `link` est nécessaire : Claude Code range la mémoire d'un projet dans un
# dossier nommé d'après son chemin absolu. Le même projet s'appelle `-Users-moi-poker`
# sur un Mac et `C--Users-moi-poker` sous Windows : deux dossiers différents, que rien
# ne permet de rapprocher. `link` donne au projet un nom stable, le même sur toutes les
# machines, et pointe son réglage `autoMemoryDirectory` vers
# ~/.claude/state-sync/projects/<nom>/memory. Claude lit et écrit alors sa mémoire
# directement dans le dépôt synchronisé — il n'y a plus rien à copier.
#
# Une passe de `sync` : commit du travail local, fusion avec le distant, push. Les
# conflits sur les .md sont résolus par `merge=union` (posé par `init`) : les deux
# versions sont gardées. Ça duplique parfois une ligne, ça ne perd jamais rien.
#
# `sync` ne bloque jamais une session : il est branché sur SessionStart et Stop, donc
# toute erreur y devient un avertissement et la sortie est toujours 0. Les autres
# commandes se lancent à la main et signalent leurs erreurs normalement.

set -uo pipefail  # pas de -e : chaque échec est décidé au cas par cas.

CONFIG_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
STATE_REPO="${CLAUDE_KIT_STATE_REPO:-$CONFIG_DIR/state-sync}"
HELPER="$(cd "$(dirname "$0")" && pwd)/memory-link.py"
PYTHON=""

log()  { printf '[sync-state] %s\n' "$1" >&2; }
warn() { printf '[sync-state] ! %s\n' "$1" >&2; }
die()  { printf '[sync-state] erreur : %s\n' "$1" >&2; exit 1; }

git_repo() { git -C "$STATE_REPO" "$@"; }

# Identité des commits ET des fusions de synchro. Sans elle, une machine où
# `git config --global user.name` n'a jamais été posé — un Git for Windows tout juste
# installé — échoue à chaque fusion, et les deux machines ne convergent plus.
IDENTITY=(-c user.name="claude-kit" -c user.email="noreply@anthropic.com")

is_windows() {
  case "$(uname -s 2>/dev/null || echo inconnu)" in
    MINGW*|MSYS*|CYGWIN*) return 0 ;;
    *) return 1 ;;
  esac
}

# Le Python natif de Windows ne comprend pas les chemins de Git Bash (/c/Users/…) :
# on lui passe la forme C:\Users\…
native() {
  if is_windows && command -v cygpath >/dev/null 2>&1; then
    cygpath -w "$1"
  else
    printf '%s' "$1"
  fi
}

# Le nom de l'interpréteur n'est pas portable : python3 sur macOS et Linux, python ou
# le lanceur `py` sur Windows.
find_python() {
  local candidate
  for candidate in python3 python; do
    if command -v "$candidate" >/dev/null 2>&1 &&
       "$candidate" -c 'import sys; sys.exit(0 if sys.version_info >= (3, 7) else 1)' \
         >/dev/null 2>&1; then
      PYTHON="$candidate"
      return 0
    fi
  done
  command -v py >/dev/null 2>&1 && { PYTHON="py -3"; return 0; }
  return 1
}

# $PYTHON n'est pas quoté : il peut valoir « py -3 », deux mots.
helper() { $PYTHON "$(native "$HELPER")" "$@"; }

# Même entrée, même nom, sur toutes les machines : « Grand Chantier » → grand-chantier.
# Les points de tête et de queue sautent aussi, ce qui écarte `.` et `..`.
normalize_name() {
  printf '%s' "$1" | LC_ALL=C tr 'A-Z' 'a-z' \
    | LC_ALL=C sed -E 's/[^a-z0-9._-]+/-/g; s/^[-.]+//; s/[-.]+$//'
}

project_root() {
  git -C "$1" rev-parse --show-toplevel 2>/dev/null || (cd "$1" && pwd)
}

# Chemin écrit dans autoMemoryDirectory. La forme ~/… reste juste sur macOS comme sous
# Windows, là où un chemin absolu ne vaudrait que pour une seule des deux machines.
memory_setting() {
  case "$STATE_REPO" in
    "$HOME"/*) printf '%s' '~/'"${STATE_REPO#"$HOME"/}/projects/$1" ;;
    *)         native "$STATE_REPO/projects/$1" ;;
  esac
}

# ------------------------------------------------------------------ init ----

cmd_init() {
  local url="${1:-}"
  [ -n "$url" ] || die "usage : sync-state.sh init <url-du-dépôt>"

  if [ -d "$STATE_REPO/.git" ]; then
    log "déjà configuré : $STATE_REPO"
    git_repo remote set-url origin "$url" || die "impossible de changer origin"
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
    git_repo init --quiet -b main || die "git init a échoué"
    git_repo remote add origin "$url" || die "impossible d'ajouter origin"
  fi

  # merge=union sur les .md : un conflit garde les deux côtés au lieu d'échouer.
  local attrs="$STATE_REPO/.gitattributes"
  if [ ! -f "$attrs" ]; then
    printf '*.md merge=union\n' >"$attrs"
    git_repo add .gitattributes >/dev/null 2>&1
  fi
  mkdir -p "$STATE_REPO/projects"

  log "configuré. Lie maintenant chaque projet : sync-state.sh link <nom> <chemin>"
}

# ------------------------------------------------------------------ link ----

cmd_link() {
  local raw="${1:-}" target="${2:-$PWD}"
  [ -n "$raw" ] || die "usage : sync-state.sh link <nom> [chemin-du-projet]"
  [ -d "$STATE_REPO/.git" ] || die "machine non configurée — lance d'abord : sync-state.sh init <url>"
  [ -d "$target" ] || die "dossier introuvable : $target"
  find_python || die "Python 3.7+ introuvable — nécessaire pour lier un projet"

  local name
  name=$(normalize_name "$raw")
  [ -n "$name" ] || die "nom invalide : « $raw »"
  [ "$name" = "$raw" ] || log "nom normalisé : « $raw » → $name"

  local root dest value settings status rc
  root=$(project_root "$target")
  dest="$STATE_REPO/projects/$name/memory"
  value=$(memory_setting "$name/memory")
  settings="$root/.claude/settings.local.json"

  # Le réglage d'abord : s'il est déjà pris par autre chose, on s'arrête avant d'avoir
  # déplacé quoi que ce soit.
  status=$(helper set "$(native "$settings")" "$value"); rc=$?
  case $rc in
    0) ;;
    3) die "$settings définit déjà autoMemoryDirectory (${status#conflict }). Je n'y touche pas : retire ce réglage à la main pour lier le projet." ;;
    *) die "écriture impossible dans $settings (${status:-erreur inconnue})" ;;
  esac
  mkdir -p "$dest" || die "création impossible : $dest"

  # La mémoire déjà accumulée sur cette machine rejoint le dossier synchronisé — à la
  # première liaison seulement. Ensuite, Claude n'écrit plus dans l'ancien dossier : il
  # est figé, et le reverser ressusciterait les souvenirs supprimés depuis.
  local backup src out migrated=0
  backup="$CONFIG_DIR/kit-backups/$(date +%Y%m%d-%H%M%S)/memory-$name"
  [ "$status" = unchanged ] || while IFS= read -r src; do
    [ -n "$src" ] || continue
    out=$(helper migrate "$src" "$(native "$dest")" "$(native "$backup")") \
      || die "migration échouée depuis $src"
    log "mémoire reprise depuis $src ($out)"
    migrated=1
    case "$out" in
      *backed_up=0*) ;;
      *) warn "des fichiers en conflit ont été mis de côté, rien n'est perdu : $backup" ;;
    esac
  done < <(helper find "$(native "$CONFIG_DIR")" "$(native "$root")")
  [ "$migrated" -eq 1 ] || [ "$status" = unchanged ] \
    || log "aucune mémoire existante pour ce projet sur cette machine"

  # settings.local.json ne doit jamais être commité dans le projet : Claude Code le
  # traiterait alors comme un réglage du dépôt et pourrait ignorer autoMemoryDirectory.
  if git -C "$root" rev-parse --git-dir >/dev/null 2>&1; then
    if git -C "$root" ls-files --error-unmatch .claude/settings.local.json >/dev/null 2>&1; then
      warn ".claude/settings.local.json est suivi par git dans ce projet. Retire-le du suivi :"
      warn "  git -C \"$root\" rm --cached .claude/settings.local.json"
    elif ! git -C "$root" check-ignore -q .claude/settings.local.json 2>/dev/null; then
      local exclude
      exclude=$(git -C "$root" rev-parse --git-path info/exclude)
      case "$exclude" in
        /*|[A-Za-z]:*) ;;
        *) exclude="$root/$exclude" ;;
      esac
      mkdir -p "$(dirname "$exclude")"
      printf '.claude/settings.local.json\n' >>"$exclude"
      log "ajouté à .git/info/exclude (local à cette machine, jamais commité)"
    fi
  fi

  case "$status" in
    unchanged) log "$root était déjà lié à « $name »" ;;
    *)         log "lié : $root → $name" ;;
  esac

  cmd_sync
}

# ---------------------------------------------------------------- unlink ----

cmd_unlink() {
  local target="${1:-$PWD}"
  [ -d "$target" ] || die "dossier introuvable : $target"
  find_python || die "Python 3.7+ introuvable"

  local root settings status rc
  root=$(project_root "$target")
  settings="$root/.claude/settings.local.json"

  # On ne retire que ce que `link` a posé : une valeur qui pointe dans le dépôt.
  status=$(helper unset "$(native "$settings")" "$(memory_setting "")"); rc=$?
  case $rc in
    0) ;;
    3) die "autoMemoryDirectory pointe ailleurs (${status#conflict }) — ce n'est pas link qui l'a posé, je n'y touche pas" ;;
    *) die "lecture impossible de $settings (${status:-erreur inconnue})" ;;
  esac

  case "$status" in
    removed*) log "délié : $root. Sa mémoire reste dans le dépôt : ${status#removed }" ;;
    *)        log "ce projet n'était pas lié" ;;
  esac
}

# ------------------------------------------------------------------ sync ----

cmd_sync() {
  # Machine non configurée : rien à faire, et surtout pas d'erreur.
  [ -d "$STATE_REPO/.git" ] || return 0

  if [ -n "$(git_repo status --porcelain 2>/dev/null)" ]; then
    git_repo add -A >/dev/null 2>&1
    git_repo "${IDENTITY[@]}" commit --quiet \
      -m "sync from $(hostname -s 2>/dev/null || echo machine)" \
      >/dev/null 2>&1 || warn "commit impossible"
  fi

  # Un dépôt injoignable ne doit pas gêner : le travail local reste commité.
  if ! git_repo fetch --quiet origin 2>/dev/null; then
    warn "distant injoignable — état local conservé, synchro au prochain démarrage"
    return 0
  fi

  local branch
  branch=$(git_repo symbolic-ref --short HEAD 2>/dev/null || echo main)

  if git_repo rev-parse --verify --quiet "origin/$branch" >/dev/null 2>&1; then
    local out conflicted
    if ! out=$(git_repo "${IDENTITY[@]}" merge --quiet --no-edit "origin/$branch" 2>&1); then
      # Relevé AVANT l'abort, qui efface justement les marques de conflit.
      conflicted=$(git_repo diff --name-only --diff-filter=U 2>/dev/null | tr '\n' ' ')
      git_repo merge --abort >/dev/null 2>&1
      # Rapporter la vraie cause : tout échec de fusion n'est pas un conflit.
      if [ -n "$conflicted" ]; then
        warn "fusion en conflit sur ${conflicted}— résous-la dans $STATE_REPO"
      else
        warn "fusion impossible : $(printf '%s' "$out" | tail -n 1)"
      fi
      return 0
    fi
  fi

  git_repo push --quiet -u origin "$branch" >/dev/null 2>&1 \
    || warn "push impossible — réessai au prochain démarrage"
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

  local names
  names=$(find "$STATE_REPO/projects" -mindepth 1 -maxdepth 1 -type d -exec basename {} \; \
    2>/dev/null | sort | tr '\n' ' ')
  log "projets    : ${names:-aucun — lie-en un avec : sync-state.sh link <nom> <chemin>}"

  local pending
  pending=$(git_repo status --porcelain 2>/dev/null | wc -l | tr -d ' ')
  log "en attente : $pending fichier(s) non commité(s)"
}

# ------------------------------------------------------------------ main ----

case "${1:-sync}" in
  init)   shift; cmd_init "$@" ;;
  link)   shift; cmd_link "$@" ;;
  unlink) shift; cmd_unlink "$@" ;;
  status) cmd_status ;;
  sync)   cmd_sync; exit 0 ;;
  *)      die "commande inconnue : $1 (init | link | unlink | sync | status)" ;;
esac
