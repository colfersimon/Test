# Config Claude Code portable

Ma configuration Claude Code, versionnée. Une commande la déploie sur n'importe quelle
machine ; toutes mes sessions suivantes la chargent automatiquement — terminal, app
desktop, IDE et sessions web.

## Installation

```bash
git clone https://github.com/colfersimon/Test.git ~/claude-kit
cd ~/claude-kit
./install.sh
```

Le script :

1. installe le CLI Claude Code s'il est absent (installeur natif officiel) ;
2. déploie `home/` dans `~/.claude/`, en **sauvegardant** tout fichier qu'il remplace ;
3. fusionne `settings.json` au lieu de l'écraser.

Options :

| Option | Effet |
| --- | --- |
| `--dry-run` | Montre chaque action, n'écrit rien |
| `--no-cli` | Déploie la config seulement (CLI déjà installé) |
| `--shell` | Ajoute les alias `cc` / `ccc` / `ccr` / `ccp` au `.zshrc` |
| `--prefix DIR` | Cible un autre répertoire que `~/.claude` |

Vérifie ensuite avec `claude doctor`, puis `/context` dans une session pour voir la
mémoire réellement chargée.

## Ce qui est déployé

```
~/.claude/
├── CLAUDE.md              préférences chargées dans chaque session, tous projets
├── rules/
│   ├── git.md             branches, commits, PR
│   └── style.md           nommage, commentaires, erreurs, tests
├── hooks/
│   └── guard-bash.py      refuse quelques commandes catastrophiques
└── settings.json          permissions pré-approuvées + branchement du hook
```

### `CLAUDE.md` et `rules/`

Chargés au début de chaque session, dans tous les projets. Ce sont des **instructions**,
pas de la configuration appliquée de force : Claude les lit et les suit, sans garantie
absolue. Pour bloquer une action quoi qu'il arrive, il faut un hook.

Les règles de projet (`.claude/rules/*.md` avec un `paths:` en frontmatter) ne se
chargent que lorsque Claude touche aux fichiers correspondants — c'est le bon endroit
pour les instructions volumineuses ou spécialisées.

### `settings.json` — permissions

La liste `allow` couvre ce qui est lisible ou réversible : lecture de fichiers, `git
status`/`diff`/`log`, `npm run`, `pytest`, `cargo test`… Chaque entrée en moins est un
popup en moins, sans rien céder de dangereux.

Volontairement **hors** de la liste, donc toujours soumis à confirmation :
`git push`, `git commit`, les suppressions, tout ce qui sort de la machine.

La liste `deny` bloque la lecture des secrets (`.env`, `~/.ssh`, credentials AWS/gcloud)
et quelques commandes système.

Pour ajuster : `claude` puis `/permissions`, ou édite `~/.claude/settings.json`.

### `hooks/guard-bash.py` — garde-fou

Hook `PreToolUse` sur l'outil Bash. Il examine la commande et :

| Commande | Décision |
| --- | --- |
| `rm -rf` visant `/`, `~`, `$HOME` ou un répertoire système | refusée |
| `chmod -R 777 /`, fork bomb | refusée |
| `git push --force`, `git reset --hard origin/main` | confirmation demandée |
| tout le reste | passe sans bruit |

Ce n'est **pas** une sandbox : il attrape les fautes de frappe qui coûtent cher, pas un
adversaire. Pour un vrai confinement, voir le réglage `sandbox` de Claude Code.

Les 26 cas de test sont dans `tests/test_guard_bash.py`.

## Gabarits par projet

`templates/` contient de quoi démarrer un nouveau dépôt :

| Fichier | À copier vers | Rôle |
| --- | --- | --- |
| `CLAUDE.md` | `<projet>/CLAUDE.md` | Mémoire du projet, avec les questions à remplir |
| `settings.json` | `<projet>/.claude/settings.json` | Permissions d'équipe + hook de formatage |
| `session-start.sh` | `<projet>/.claude/hooks/` | Prépare l'environnement des sessions web |

Alternative pour un dépôt existant : lancer `/init` dedans, qui génère un `CLAUDE.md`
à partir du code réel, puis l'affiner.

## Hiérarchie des fichiers de mémoire

Du plus large au plus spécifique — tous sont concaténés, le plus spécifique est lu en
dernier :

| Portée | Emplacement |
| --- | --- |
| Organisation | `/Library/Application Support/ClaudeCode/CLAUDE.md` (macOS) |
| **Utilisateur** | **`~/.claude/CLAUDE.md`** ← ce kit |
| Projet | `<projet>/CLAUDE.md` ou `<projet>/.claude/CLAUDE.md` |
| Projet, privé | `<projet>/CLAUDE.local.md` (à gitignorer) |

Même logique pour les réglages : `~/.claude/settings.json` → `.claude/settings.json`
→ `.claude/settings.local.json`, chaque niveau surchargeant le précédent.

## Mettre à jour

```bash
cd ~/claude-kit && git pull && ./install.sh
```

Relancer est sans risque : les fichiers identiques sont laissés tels quels, et tout
remplacement est sauvegardé dans `~/.claude/kit-backups/<horodatage>/`.

**Les réglages que tu as changés à la main sont conservés.** La fusion applique :
objets fusionnés récursivement, tableaux additionnés (les permissions s'accumulent),
et pour une valeur simple déjà présente, **la tienne gagne** — le script affiche alors
ce qu'il a laissé en place.

Après avoir édité `~/.claude/CLAUDE.md` ou `settings.json` directement, reporte le
changement ici pour qu'il te suive sur les autres machines.

## Revenir en arrière

```bash
ls ~/.claude/kit-backups/                          # les sauvegardes horodatées
cp -r ~/.claude/kit-backups/<horodatage>/. ~/.claude/
```

Retirer le kit sans désinstaller Claude Code :

```bash
rm -f  ~/.claude/CLAUDE.md ~/.claude/hooks/guard-bash.py
rm -f  ~/.claude/rules/git.md ~/.claude/rules/style.md
# puis retirer le bloc "hooks" de ~/.claude/settings.json
```

Les alias éventuellement ajoutés au shell sont dans un bloc délimité par
`# >>> claude-kit >>>` dans le `.zshrc`.

## Tests

```bash
python3 tests/test_guard_bash.py     # 26 cas sur le garde-fou
./install.sh --dry-run --no-cli --prefix /tmp/essai
```

## Limites

- L'installation demande un accès au shell de la machine cible : elle se lance **depuis
  cette machine**. Une session Claude Code dans le cloud tourne dans un conteneur isolé
  et ne peut rien installer sur ton Mac.
- Le hook a besoin de `python3`. macOS le fournit avec les Command Line Tools
  (`xcode-select --install`). Sans lui, la fusion de `settings.json` est ignorée et le
  script dépose ses réglages dans `settings.json.kit-new`.
- `~/.claude/` contient aussi des données gérées par Claude Code (sessions, mémoire
  automatique, plugins). Le script ne touche qu'aux quatre chemins listés plus haut.
