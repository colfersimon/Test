#!/usr/bin/env sh
#
# Lance guard-bash.py avec l'interpréteur Python disponible, et lui transmet stdin.
#
# Raison d'être : le nom de la commande Python n'est pas portable. macOS et Linux ont
# `python3` ; Windows (Git Bash) a `python` ou le lanceur `py`. Un hook qui coderait
# `python3` en dur échouerait en silence sur Windows.
#
# Sans Python du tout, on sort en 0 sans rien écrire : le garde-fou disparaît, mais il
# ne bloque jamais un outil.

set -u

HOOK_DIR=$(dirname "$0")
GUARD="$HOOK_DIR/guard-bash.py"

[ -f "$GUARD" ] || exit 0

# Un `python` en version 2 traîne encore sur de vieux systèmes : on vérifie avant.
usable() {
  command -v "$1" >/dev/null 2>&1 || return 1
  "$1" -c 'import sys; sys.exit(0 if sys.version_info >= (3, 7) else 1)' >/dev/null 2>&1
}

for candidate in python3 python; do
  if usable "$candidate"; then
    exec "$candidate" "$GUARD"
  fi
done

# Lanceur Windows, en dernier recours.
if command -v py >/dev/null 2>&1; then
  exec py -3 "$GUARD"
fi

exit 0
