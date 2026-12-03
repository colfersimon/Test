#!/usr/bin/env bash
#
# Installe Claude Code et déploie cette configuration portable dans ~/.claude.
#
#   ./install.sh                 # installe le CLI si absent, puis déploie la config
#   ./install.sh --dry-run       # montre ce qui serait fait, ne touche à rien
#   ./install.sh --no-cli        # déploie la config seulement (CLI déjà installé)
#   ./install.sh --shell         # ajoute aussi les alias au fichier rc du shell
#   ./install.sh --prefix DIR    # cible un autre répertoire que ~/.claude
#
# Le script est idempotent : le relancer met à jour sans dupliquer.
# Rien n'est écrasé sans sauvegarde préalable dans <prefix>/kit-backups/<horodatage>/.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$SCRIPT_DIR/home"
DEST="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP=""

DRY_RUN=0
INSTALL_CLI=1
SETUP_SHELL=0

MARK_BEGIN="# >>> claude-kit >>>"
MARK_END="# <<< claude-kit <<<"

# ---------------------------------------------------------------- sortie ----

if [ -t 1 ]; then
  BOLD=$'\033[1m'; DIM=$'\033[2m'; RED=$'\033[31m'; GREEN=$'\033[32m'
  YELLOW=$'\033[33m'; RESET=$'\033[0m'
else
  BOLD=""; DIM=""; RED=""; GREEN=""; YELLOW=""; RESET=""
fi

step() { printf '\n%s==>%s %s%s%s\n' "$BOLD" "$RESET" "$BOLD" "$1" "$RESET"; }
info() { printf '    %s\n' "$1"; }
ok()   { printf '    %s✓%s %s\n' "$GREEN" "$RESET" "$1"; }
warn() { printf '    %s!%s %s\n' "$YELLOW" "$RESET" "$1"; }
die()  { printf '\n%serreur:%s %s\n' "$RED" "$RESET" "$1" >&2; exit 1; }
dry()  { printf '    %s[dry-run]%s %s\n' "$DIM" "$RESET" "$1"; }

usage() { sed -n '2,12p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0; }

# ------------------------------------------------------------- arguments ----

while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY_RUN=1 ;;
    --no-cli)  INSTALL_CLI=0 ;;
    --shell)   SETUP_SHELL=1 ;;
    --prefix)  [ $# -ge 2 ] || die "--prefix attend un répertoire"; DEST="$2"; shift ;;
    -h|--help) usage ;;
    *)         die "option inconnue : $1 (voir --help)" ;;
  esac
  shift
done

[ -d "$SRC" ] || die "répertoire source introuvable : $SRC"

# ------------------------------------------------------------- outillage ----

# Git Bash sur Windows rapporte MINGW64_NT / MSYS_NT. Les scripts bash y tournent, mais
# l'installeur natif de Claude Code y est un script PowerShell, pas ce shell-ci.
is_windows() {
  case "$(uname -s 2>/dev/null || echo inconnu)" in
    MINGW*|MSYS*|CYGWIN*) return 0 ;;
    *) return 1 ;;
  esac
}

# Le nom de l'interpréteur Python n'est pas portable : python3 sur macOS et Linux,
# python ou le lanceur `py` sur Windows.
find_python() {
  local candidate
  for candidate in python3 python; do
    if command -v "$candidate" >/dev/null 2>&1 &&
       "$candidate" -c 'import sys; sys.exit(0 if sys.version_info >= (3, 7) else 1)' \
         >/dev/null 2>&1; then
      printf '%s' "$candidate"
      return 0
    fi
  done
  if command -v py >/dev/null 2>&1; then
    printf 'py -3'
    return 0
  fi
  return 1
}

# Sauvegarde un fichier existant avant de le remplacer. Le répertoire de
# sauvegarde n'est créé que si quelque chose doit vraiment y être copié.
backup_file() {
  local target="$1"
  [ -e "$target" ] || return 0
  if [ -z "$BACKUP" ]; then
    BACKUP="$DEST/kit-backups/$STAMP"
    [ "$DRY_RUN" -eq 1 ] || mkdir -p "$BACKUP"
  fi
  local rel="${target#"$DEST"/}"
  if [ "$DRY_RUN" -eq 1 ]; then
    dry "sauvegarde $rel -> kit-backups/$STAMP/$rel"
  else
    mkdir -p "$BACKUP/$(dirname "$rel")"
    cp -p "$target" "$BACKUP/$rel"
  fi
}

# Copie un fichier s'il diffère de la destination, en sauvegardant l'ancien.
deploy_file() {
  local src="$1" dst="$2" rel="${2#"$DEST"/}"
  if [ -e "$dst" ] && cmp -s "$src" "$dst"; then
    info "$rel ${DIM}(déjà à jour)${RESET}"
    return 0
  fi
  backup_file "$dst"
  if [ "$DRY_RUN" -eq 1 ]; then
    dry "écrit $rel"
    return 0
  fi
  mkdir -p "$(dirname "$dst")"
  cp "$src" "$dst"
  ok "$rel"
}

# ---------------------------------------------------- 1. le CLI en local ----

step "Claude Code (CLI)"

if command -v claude >/dev/null 2>&1; then
  ok "déjà installé : $(claude --version 2>/dev/null || echo 'version inconnue')"
elif [ "$INSTALL_CLI" -eq 0 ]; then
  warn "absent du PATH, et --no-cli demandé : installation ignorée"
elif is_windows; then
  warn "sous Windows, l'installeur est un script PowerShell : lance-le depuis PowerShell,"
  warn "puis relance ce script avec --no-cli."
  info "  irm https://claude.ai/install.ps1 | iex"
elif [ "$DRY_RUN" -eq 1 ]; then
  dry "curl -fsSL https://claude.ai/install.sh | bash"
else
  info "installation via l'installeur natif…"
  curl -fsSL https://claude.ai/install.sh | bash
  if ! command -v claude >/dev/null 2>&1; then
    warn "installé, mais 'claude' n'est pas encore dans le PATH de ce shell."
    warn "ajoute ~/.local/bin à ton PATH, ou ouvre un nouveau terminal."
  else
    ok "installé : $(claude --version 2>/dev/null || echo 'version inconnue')"
  fi
fi

# ------------------------------------------------------ 2. la config ~/.claude ----

step "Configuration dans $DEST"

[ "$DRY_RUN" -eq 1 ] || mkdir -p "$DEST"

deploy_file "$SRC/CLAUDE.md" "$DEST/CLAUDE.md"

for rule in "$SRC"/rules/*.md; do
  [ -e "$rule" ] || continue
  deploy_file "$rule" "$DEST/rules/$(basename "$rule")"
done

for hook in "$SRC"/hooks/*; do
  [ -e "$hook" ] || continue
  deploy_file "$hook" "$DEST/hooks/$(basename "$hook")"
  [ "$DRY_RUN" -eq 1 ] || chmod +x "$DEST/hooks/$(basename "$hook")"
done

# ------------------------------------------------------ 3. settings.json ----

step "Réglages (settings.json)"

SETTINGS="$DEST/settings.json"
PYTHON="$(find_python || true)"

if [ -z "$PYTHON" ]; then
  warn "aucun Python 3.7+ trouvé : fusion impossible."
  if [ "$DRY_RUN" -eq 0 ]; then
    cp "$SRC/settings.json" "$SETTINGS.kit-new"
    warn "réglages proposés déposés dans $SETTINGS.kit-new — fusionne-les à la main."
  fi
elif [ ! -e "$SETTINGS" ]; then
  if [ "$DRY_RUN" -eq 1 ]; then
    dry "crée settings.json"
  else
    mkdir -p "$DEST"
    cp "$SRC/settings.json" "$SETTINGS"
    ok "settings.json créé"
  fi
else
  MERGED="$(mktemp)"
  trap 'rm -f "$MERGED"' EXIT
  # stderr de merge-json.py liste les réglages existants qui ont été conservés.
  # $PYTHON n'est pas quoté : il peut valoir « py -3 », deux mots.
  if $PYTHON "$SCRIPT_DIR/lib/merge-json.py" "$SETTINGS" "$SRC/settings.json" >"$MERGED"; then
    if cmp -s "$MERGED" "$SETTINGS"; then
      info "settings.json ${DIM}(déjà à jour)${RESET}"
    else
      backup_file "$SETTINGS"
      if [ "$DRY_RUN" -eq 1 ]; then
        dry "fusionne settings.json"
      else
        cp "$MERGED" "$SETTINGS"
        ok "settings.json fusionné (tes réglages existants sont conservés)"
      fi
    fi
  else
    die "la fusion de settings.json a échoué — rien n'a été modifié"
  fi
fi

# ------------------------------------------------- 4. alias du terminal ----

if [ "$SETUP_SHELL" -eq 1 ]; then
  step "Alias du terminal"

  case "$(basename "${SHELL:-/bin/zsh}")" in
    zsh)  RC="$HOME/.zshrc" ;;
    bash) RC="$HOME/.bash_profile"; [ -f "$HOME/.bashrc" ] && RC="$HOME/.bashrc" ;;
    *)    RC="" ;;
  esac

  if [ -z "$RC" ]; then
    warn "shell non reconnu (${SHELL:-inconnu}) : ajoute les alias à la main."
  else
    BLOCK="$MARK_BEGIN
alias cc='claude'
alias ccc='claude --continue'
alias ccr='claude --resume'
alias ccp='claude --permission-mode plan'
$MARK_END"

    if [ "$DRY_RUN" -eq 1 ]; then
      dry "met à jour le bloc claude-kit dans $RC"
    else
      if [ -f "$RC" ] && grep -qF "$MARK_BEGIN" "$RC"; then
        cp -p "$RC" "$RC.claude-kit.bak"
        # Retire l'ancien bloc avant de réécrire le nouveau : le script reste idempotent.
        awk -v b="$MARK_BEGIN" -v e="$MARK_END" \
          'index($0,b){skip=1} !skip{print} index($0,e){skip=0}' \
          "$RC.claude-kit.bak" >"$RC"
      fi
      printf '\n%s\n' "$BLOCK" >>"$RC"
    fi
    ok "alias cc / ccc / ccr / ccp dans $(basename "$RC")"
    info "${DIM}actifs au prochain terminal, ou : source $RC${RESET}"
  fi
fi

# --------------------------------------------------------------- bilan ----

step "Bilan"

if [ "$DRY_RUN" -eq 1 ]; then
  info "aucune modification : c'était un essai à blanc."
  info "relance sans --dry-run pour appliquer."
  exit 0
fi

[ -n "$BACKUP" ] && info "sauvegardes : $BACKUP"

info "déployé dans $DEST :"
info "  CLAUDE.md          préférences chargées dans chaque session"
info "  rules/             conventions git et style"
info "  hooks/             garde-fou sur les commandes destructrices"
info "  settings.json      permissions pré-approuvées"

printf '\n'
info "vérifie l'ensemble avec :  ${BOLD}claude doctor${RESET}"
info "puis, dans un projet :     ${BOLD}claude${RESET}  → /context pour voir la mémoire chargée"
