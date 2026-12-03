#!/usr/bin/env python3
"""Garde-fou PreToolUse sur les commandes Bash.

Lit le JSON du hook sur stdin et refuse (ou fait confirmer) une poignée de commandes
catastrophiques. Tout le reste passe sans bruit : le hook n'écrit rien et sort en 0,
ce qui laisse le flux de permissions normal décider.

Le hook est volontairement étroit. Il n'est pas une sandbox : il attrape les fautes de
frappe qui coûtent cher, pas un adversaire.
"""

from __future__ import annotations  # macOS livre Python 3.9 : PEP 604 (`X | None`) y casse.

import json
import re
import sys

# (regex, décision, raison) — la première correspondance gagne.
RULES: list[tuple[str, str, str]] = [
    (
        # rm -rf / , rm -rf ~ , rm -rf $HOME, rm -rf /* ... (racine ou home nus)
        r"\brm\b[^|;&]*\s-[a-zA-Z]*[rR][a-zA-Z]*f|\brm\b[^|;&]*\s-[a-zA-Z]*f[a-zA-Z]*[rR]",
        "check_rm_target",
        "",
    ),
    (
        r"\bgit\s+push\b[^|;&]*\s(--force\b|-f\b)",
        "ask",
        "push --force : à confirmer, surtout sur une branche partagée.",
    ),
    (
        r"\bchmod\b[^|;&]*\s-[a-zA-Z]*R[a-zA-Z]*\s+777\s+/(\s|$)",
        "deny",
        "chmod -R 777 sur la racine : refusé.",
    ),
    (
        r"\bgit\s+reset\b[^|;&]*--hard\b[^|;&]*\borigin/(main|master)\b",
        "ask",
        "reset --hard sur la branche par défaut : les changements locaux seront perdus.",
    ),
    (
        r":\(\)\s*\{\s*:\s*\|\s*:\s*&\s*\}\s*;\s*:",
        "deny",
        "fork bomb : refusé.",
    ),
]

# Cibles de `rm -rf` considérées comme catastrophiques.
#
# La distinction qui compte : sous un répertoire système, tout sous-chemin est fatal
# (`/usr/lib` autant que `/usr`) ; sous le home ou /Users, un sous-chemin précis est du
# travail normal (`rm -rf ~/projets/tmp`) et doit passer. Seule la forme nue, ou son
# glob, est refusée là.
FATAL_RM_TARGETS = re.compile(
    r"""\s(
        /                                   # la racine nue
      | /\*
      | ~ | ~/ | ~/\*                       # le home nu
      | \$HOME | \$\{HOME\} | \$HOME/\*
      | /Users (/\*)?                       # mais pas /Users/moi/un-projet
      | /(bin|boot|dev|etc|lib|proc|sys|usr|var|System|Library|Applications)
        (/[^\s;|&]*)?                       # ici, tout sous-chemin est fatal
    )(\s|$|;)""",
    re.VERBOSE,
)


def decide(command: str) -> tuple[str, str] | None:
    """Retourne (décision, raison) ou None si la commande ne déclenche aucune règle."""
    for pattern, decision, reason in RULES:
        if not re.search(pattern, command):
            continue
        if decision == "check_rm_target":
            if FATAL_RM_TARGETS.search(command):
                return (
                    "deny",
                    "rm -rf visant la racine, le home ou un répertoire système : refusé. "
                    "Si c'est volontaire, lance-le toi-même dans un terminal.",
                )
            return None
        return decision, reason
    return None


def main() -> int:
    try:
        payload = json.load(sys.stdin)
    except (json.JSONDecodeError, ValueError):
        return 0  # Pas de JSON exploitable : on ne bloque rien.

    command = (payload.get("tool_input") or {}).get("command")
    if not isinstance(command, str) or not command.strip():
        return 0

    verdict = decide(command)
    if verdict is None:
        return 0

    decision, reason = verdict
    json.dump(
        {
            "hookSpecificOutput": {
                "hookEventName": "PreToolUse",
                "permissionDecision": decision,
                "permissionDecisionReason": reason,
            }
        },
        sys.stdout,
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
