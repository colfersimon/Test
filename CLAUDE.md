# claude-kit

Configuration Claude Code portable et versionnée. `install.sh` la déploie dans
`~/.claude` sur une machine de travail. Voir `README.md` pour l'usage.

## Disposition

| Chemin | Rôle |
| --- | --- |
| `home/` | Déployé tel quel dans `~/.claude/` |
| `templates/` | Gabarits à copier dans un autre dépôt — jamais déployés |
| `lib/` | Outils appelés par `install.sh` |
| `tests/` | Tests des scripts |

`home/` est la **seule** source de ce qui atterrit dans `~/.claude`. Ajouter un fichier
là suffit : `install.sh` parcourt `home/rules/*.md` et `home/hooks/*` en boucle, il n'y a
pas de liste à tenir à jour ailleurs.

## Commandes

| But | Commande |
| --- | --- |
| Tests | `python3 tests/test_guard_bash.py` et `./tests/test_sync_state.sh` |
| Essai à blanc | `./install.sh --dry-run --no-cli --prefix /tmp/essai` |
| Syntaxe du shell | `bash -n install.sh home/hooks/sync-state.sh` |

## Avant de proposer un changement

- `bash -n install.sh` et les tests passent.
- L'essai à blanc sur un préfixe jetable ne crée **aucun** fichier, et un second passage
  de l'installation réel annonce « déjà à jour » partout.

## Conventions

- Les fichiers destinés à l'utilisateur (`home/`, `templates/`, `README.md`) sont en
  français. Le code, les identifiants et les messages de commit restent en anglais.
- `install.sh` ne remplace jamais un fichier sans le sauvegarder d'abord via
  `backup_file`. Toute nouvelle écriture passe par `deploy_file`, qui s'en charge.
- Le mode `--dry-run` doit rester une garantie stricte : aucune écriture, aucune
  création de répertoire. Un `✓` en dry-run est un bug — c'est `dry` qu'il faut appeler.

## Pièges

- **macOS livre Python 3.9.** Pas de syntaxe PEP 604 (`X | None`) évaluée à l'exécution :
  les scripts Python commencent par `from __future__ import annotations`.
- `merge-json.py` fait gagner l'**existant** sur les valeurs simples. C'est délibéré :
  une mise à jour du kit ne doit pas changer en silence un réglage posé à la main. Pour
  imposer une nouvelle valeur, il faut la documenter, pas inverser la règle de fusion.
- `settings.json` invalide = tous les réglages de ce fichier sont ignorés en silence par
  Claude Code. D'où la fusion en fichier temporaire, validée avant d'être copiée.
- **Le kit tourne sur macOS, Linux et Windows (Git Bash).** Donc : pas de `python3` en
  dur (le nom varie — `python`, `py -3`), pas de chemin absolu de type `/usr/bin`, et
  `uname -s` pour détecter Windows (`MINGW*`, `MSYS*`).
- `sync-state.sh sync` ne doit **jamais** faire échouer une session : il est branché sur
  `SessionStart` et `Stop`. Toute erreur y devient un avertissement, la sortie est
  toujours 0, et une machine non configurée est un no-op silencieux. Les autres
  commandes (`init`, `link`, `unlink`) sont lancées à la main : elles, au contraire,
  doivent échouer bruyamment.
- **Le dossier mémoire d'un projet porte son chemin absolu** (`/Users/x/poker` →
  `-Users-x-poker`). Le même projet a donc un nom différent sur chaque machine, et
  copier ces dossiers ne fait rien converger. C'est pour ça que `link` pose
  `autoMemoryDirectory` vers un nom stable dans le dépôt : ne pas revenir à une
  synchro par copie.
- Toute opération git de la synchro qui crée un commit — `commit` **et** `merge` —
  passe `IDENTITY`. Une machine sans `git config --global user.name` (un Git for
  Windows neuf) échouerait sinon à chaque fusion. Le test l'attrape parce que chaque
  machine simulée a un `HOME` vierge : ne pas le remplacer par le vrai `HOME`.
- Le Python natif de Windows ne lit pas les chemins Git Bash (`/c/Users/…`) : tout
  chemin passé à `memory-link.py` passe par `native()`.
