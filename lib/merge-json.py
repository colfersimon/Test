#!/usr/bin/env python3
"""Fusionne deux fichiers JSON de configuration, sans écraser les choix de l'utilisateur.

    merge-json.py BASE OVERLAY   # écrit le résultat sur stdout

Règles de fusion :

  * objet   : fusion récursive, clé par clé ;
  * tableau : union en préservant l'ordre (BASE d'abord, puis les entrées d'OVERLAY
              absentes) — c'est ce qui fait que les listes de permissions s'additionnent
              au lieu de se remplacer ;
  * scalaire: BASE gagne. Un réglage déjà posé par l'utilisateur n'est jamais changé
              en silence ; les valeurs d'OVERLAY ignorées sont listées sur stderr.

BASE est la config existante de l'utilisateur, OVERLAY celle du kit.
"""

from __future__ import annotations  # macOS livre Python 3.9 : PEP 604 (`X | None`) y casse.

import json
import sys

skipped: list[str] = []


def _key(item: object) -> str:
    """Clé d'identité stable pour dédupliquer une entrée de tableau."""
    if isinstance(item, (dict, list)):
        return json.dumps(item, sort_keys=True)
    return repr(item)


def merge(base: object, overlay: object, path: str = "") -> object:
    if isinstance(base, dict) and isinstance(overlay, dict):
        out = dict(base)
        for key, value in overlay.items():
            sub = f"{path}.{key}" if path else key
            out[key] = merge(base[key], value, sub) if key in base else value
        return out

    if isinstance(base, list) and isinstance(overlay, list):
        out = list(base)
        seen = {_key(item) for item in base}
        for item in overlay:
            if _key(item) not in seen:
                seen.add(_key(item))
                out.append(item)
        return out

    # Types incompatibles ou scalaires : l'existant l'emporte.
    if base != overlay:
        skipped.append(f"{path or '<racine>'} (gardé {base!r}, kit proposait {overlay!r})")
    return base


def main(argv: list[str]) -> int:
    if len(argv) != 3:
        print(__doc__, file=sys.stderr)
        return 2

    try:
        with open(argv[1], encoding="utf-8") as fh:
            base = json.load(fh)
    except FileNotFoundError:
        base = {}
    except json.JSONDecodeError as exc:
        print(f"erreur: {argv[1]} n'est pas du JSON valide ({exc})", file=sys.stderr)
        return 1

    with open(argv[2], encoding="utf-8") as fh:
        overlay = json.load(fh)

    merged = merge(base, overlay)
    json.dump(merged, sys.stdout, indent=2, ensure_ascii=False)
    sys.stdout.write("\n")

    for entry in skipped:
        print(f"  conservé : {entry}", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
