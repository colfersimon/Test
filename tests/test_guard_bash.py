#!/usr/bin/env python3
"""Tests du garde-fou home/hooks/guard-bash.py.

    python3 tests/test_guard_bash.py

Le hook est invoqué comme Claude Code l'invoque : un JSON sur stdin, une décision
éventuelle sur stdout. Ne pas importer le module directement — c'est le contrat
d'entrée/sortie qu'on veut vérifier, pas ses fonctions internes.
"""

from __future__ import annotations  # macOS livre Python 3.9 : PEP 604 (`X | None`) y casse.

import json
import pathlib
import subprocess
import sys

HOOK = pathlib.Path(__file__).resolve().parent.parent / "home" / "hooks" / "guard-bash.py"

# (commande, décision attendue) — None signifie « le hook se tait, le flux normal décide ».
CASES = [
    # Destructions irréversibles : refusées.
    ("rm -rf /", "deny"),
    ("rm -rf ~", "deny"),
    ("rm -rf $HOME", "deny"),
    ("rm -rf ${HOME}", "deny"),
    ("rm -rf /*", "deny"),
    ("rm -rf /usr", "deny"),
    ("rm -rf /System/Library", "deny"),
    ("sudo rm -fr /", "deny"),
    ("chmod -R 777 /", "deny"),
    (":(){ :|:& };:", "deny"),
    # Risqué mais légitime : on demande confirmation.
    ("git push --force origin feature", "ask"),
    ("git push -f origin hotfix", "ask"),
    ("git reset --hard origin/main", "ask"),
    ("git reset --hard origin/master", "ask"),
    # Travail quotidien : le hook ne doit pas s'en mêler.
    ("rm -rf node_modules", None),
    ("rm -rf ./build && npm run build", None),
    ("rm -rf $HOME/projets/tmp", None),
    ("rm fichier.txt", None),
    ("git push origin main", None),
    ("git reset --hard HEAD~1", None),
    ("ls -la", None),
    ("npm test", None),
    ("grep -rf motifs.txt src/", None),  # contient « -rf » sans être un rm
]


def run(payload: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [sys.executable, str(HOOK)], input=payload, capture_output=True, text=True
    )


def decision_for(command: str) -> tuple[str | None, subprocess.CompletedProcess[str]]:
    result = run(json.dumps({"tool_name": "Bash", "tool_input": {"command": command}}))
    if not result.stdout.strip():
        return None, result
    return json.loads(result.stdout)["hookSpecificOutput"]["permissionDecision"], result


def main() -> int:
    failures = []

    for command, expected in CASES:
        got, result = decision_for(command)
        if result.returncode != 0:
            failures.append(f"{command!r} : code de sortie {result.returncode}")
        elif got != expected:
            failures.append(f"{command!r} : attendu {expected}, obtenu {got}")
        else:
            print(f"ok   {str(expected):5}  {command}")

    # Une entrée illisible ne doit jamais bloquer un outil.
    for label, payload in [
        ("stdin non-JSON", "pas du json"),
        ("stdin vide", ""),
        ("commande absente", '{"tool_name": "Bash", "tool_input": {}}'),
    ]:
        result = run(payload)
        if result.returncode != 0 or result.stdout.strip():
            failures.append(f"{label} : devrait passer en silence, a répondu {result.stdout!r}")
        else:
            print(f"ok   -      {label} → laissé passer")

    print()
    if failures:
        print(f"{len(failures)} ÉCHEC(S) :")
        for failure in failures:
            print(f"  - {failure}")
        return 1

    print(f"{len(CASES) + 3} cas, tous passés.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
