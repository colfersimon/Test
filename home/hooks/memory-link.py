#!/usr/bin/env python3
"""Outils de liaison mémoire pour sync-state.sh.

    memory-link.py find    <config_dir> <racine_projet>
    memory-link.py migrate <memoire_source> <memoire_cible> <dossier_sauvegarde>
    memory-link.py set     <settings.local.json> <valeur>
    memory-link.py unset   <settings.local.json> <prefixe>

Pourquoi ce fichier existe : Claude Code range la mémoire d'un projet dans un
dossier nommé d'après son chemin absolu (`/Users/moi/poker` → `-Users-moi-poker`).
Le même projet sur un Mac et sous Windows a donc deux dossiers différents, et
aucune copie de ces dossiers ne ferait converger les deux machines.
`sync-state.sh link` contourne le problème : il pointe le réglage
`autoMemoryDirectory` du projet vers un nom stable, choisi par l'utilisateur, à
l'intérieur du dépôt synchronisé. Ce module fait les parties qui demandent de lire
du JSON ou de comparer des chemins de façon portable.

Codes de sortie : 0 succès, 2 usage ou fichier illisible, 3 conflit.
"""

from __future__ import annotations  # macOS livre Python 3.9 : PEP 604 (`X | None`) y casse.

import filecmp
import json
import os
import re
import shutil
import sys

KEY = "autoMemoryDirectory"


# --------------------------------------------------------------------- find ----


def sanitize(path: str) -> str:
    """Nom de dossier que Claude Code dérive d'un chemin absolu."""
    return re.sub(r"[^A-Za-z0-9]", "-", path)


def norm(path: str) -> str:
    return os.path.normcase(os.path.realpath(path))


def first_cwd(project_dir: str) -> str | None:
    """Premier `cwd` trouvé dans les transcripts d'un dossier projet."""
    for name in sorted(os.listdir(project_dir)):
        if not name.endswith(".jsonl"):
            continue
        try:
            with open(os.path.join(project_dir, name), encoding="utf-8", errors="replace") as fh:
                for line in fh:
                    if '"cwd"' not in line:
                        continue
                    try:
                        cwd = json.loads(line).get("cwd")
                    except (json.JSONDecodeError, AttributeError):
                        continue
                    if isinstance(cwd, str) and cwd:
                        return cwd
        except OSError:
            continue
    return None


def cmd_find(config_dir: str, project_root: str) -> int:
    """Liste les dossiers de mémoire existants qui appartiennent à ce projet.

    Deux méthodes, parce qu'aucune ne suffit seule : le nom du dossier (dérivé du
    chemin, mais la règle exacte peut changer d'une version à l'autre), et le `cwd`
    enregistré dans les transcripts (fiable, mais les transcripts sont purgés après
    `cleanupPeriodDays` alors que la mémoire, elle, reste).
    """
    projects = os.path.join(config_dir, "projects")
    if not os.path.isdir(projects):
        return 0

    root = norm(project_root)
    expected = sanitize(os.path.realpath(project_root)).lower()

    for name in sorted(os.listdir(projects)):
        project_dir = os.path.join(projects, name)
        memory = os.path.join(project_dir, "memory")
        if not os.path.isdir(memory) or not os.listdir(memory):
            continue

        match = name.lower() == expected
        if not match:
            cwd = first_cwd(project_dir)
            if cwd:
                here = norm(cwd)
                # Une session lancée dans un sous-dossier appartient au même projet.
                match = here == root or here.startswith(root.rstrip(os.sep) + os.sep)
        if match:
            print(memory)
    return 0


# ------------------------------------------------------------------ migrate ----


def union_lines(kept: str, incoming: str) -> str:
    """Les lignes de `kept`, puis celles de `incoming` qu'il n'a pas déjà."""
    lines = kept.splitlines()
    seen = set(lines)
    for line in incoming.splitlines():
        if line not in seen:
            lines.append(line)
            seen.add(line)
    return "\n".join(lines) + "\n"


def cmd_migrate(source: str, target: str, backup: str) -> int:
    """Verse une mémoire existante dans le dossier synchronisé, sans rien perdre.

    Fichier absent de la cible : copié. Identique : ignoré. MEMORY.md différent :
    fusionné ligne à ligne — c'est un index à une ligne par souvenir, l'union de deux
    index est donc l'index des deux. Tout autre fichier différent : la cible est
    gardée et la version locale part en sauvegarde, signalée à l'utilisateur.
    """
    counts = {"copied": 0, "identical": 0, "merged": 0, "backed_up": 0}

    for dirpath, _dirs, files in os.walk(source):
        for fname in files:
            src = os.path.join(dirpath, fname)
            rel = os.path.relpath(src, source)
            dst = os.path.join(target, rel)

            if not os.path.exists(dst):
                os.makedirs(os.path.dirname(dst), exist_ok=True)
                shutil.copy2(src, dst)
                counts["copied"] += 1
            elif filecmp.cmp(src, dst, shallow=False):
                counts["identical"] += 1
            elif fname == "MEMORY.md":
                with open(dst, encoding="utf-8") as fh:
                    kept = fh.read()
                with open(src, encoding="utf-8") as fh:
                    incoming = fh.read()
                write_text(dst, union_lines(kept, incoming))
                counts["merged"] += 1
            else:
                saved = os.path.join(backup, rel)
                os.makedirs(os.path.dirname(saved), exist_ok=True)
                shutil.copy2(src, saved)
                counts["backed_up"] += 1

    print(" ".join(f"{key}={value}" for key, value in counts.items()))
    return 0


# ---------------------------------------------------------------- set/unset ----


def write_text(path: str, text: str) -> None:
    """Écriture atomique : un fichier à moitié écrit ne doit jamais rester."""
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(text)
    os.replace(tmp, path)


def load_settings(path: str) -> dict:
    try:
        with open(path, encoding="utf-8") as fh:
            data = json.load(fh)
    except FileNotFoundError:
        return {}
    except json.JSONDecodeError as exc:
        # Un réglage illisible n'est pas écrasé : ce serait perdre ce qu'il contient.
        print(f"illisible ({exc})")
        raise SystemExit(2)
    if not isinstance(data, dict):
        print("illisible (pas un objet JSON)")
        raise SystemExit(2)
    return data


def save_settings(path: str, data: dict) -> None:
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    write_text(path, json.dumps(data, indent=2, ensure_ascii=False) + "\n")


def cmd_set(path: str, value: str) -> int:
    data = load_settings(path)
    current = data.get(KEY)
    if current == value:
        print("unchanged")
        return 0
    if current is not None:
        # Une valeur posée à la main ou par autre chose : on ne l'écrase pas.
        print(f"conflict {current}")
        return 3
    data[KEY] = value
    save_settings(path, data)
    print("set")
    return 0


def cmd_unset(path: str, prefix: str) -> int:
    data = load_settings(path)
    current = data.get(KEY)
    if current is None:
        print("absent")
        return 0
    if not isinstance(current, str) or not current.startswith(prefix):
        # Ne retirer que ce que `link` a posé.
        print(f"conflict {current}")
        return 3
    del data[KEY]
    save_settings(path, data)
    print(f"removed {current}")
    return 0


# --------------------------------------------------------------------- main ----

COMMANDS = {
    "find": (cmd_find, 2),
    "migrate": (cmd_migrate, 3),
    "set": (cmd_set, 2),
    "unset": (cmd_unset, 2),
}


def main(argv: list[str]) -> int:
    if len(argv) < 2 or argv[1] not in COMMANDS:
        print(__doc__, file=sys.stderr)
        return 2
    func, arity = COMMANDS[argv[1]]
    if len(argv) - 2 != arity:
        print(__doc__, file=sys.stderr)
        return 2
    return func(*argv[2:])


if __name__ == "__main__":
    sys.exit(main(sys.argv))
