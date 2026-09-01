# Config Claude Code portable

Ma configuration Claude Code, versionnée. Une commande la déploie sur n'importe quelle
machine ; toutes mes sessions suivantes la chargent automatiquement — terminal, app
desktop, IDE et sessions web.

## Installation

### macOS et Linux

```bash
git clone https://github.com/colfersimon/Test.git ~/claude-kit
cd ~/claude-kit
./install.sh
```

### Windows

Installe d'abord [Git for Windows](https://git-scm.com/downloads/win) — il fournit Git
Bash, ce qui permet aux scripts et aux hooks de ce kit de tourner sans variante
PowerShell à maintenir. Puis, dans PowerShell :

```powershell
irm https://claude.ai/install.ps1 | iex
```

Puis, dans **Git Bash** :

```bash
git clone https://github.com/colfersimon/Test.git ~/claude-kit
cd ~/claude-kit
./install.sh --no-cli
```

`$HOME` sous Git Bash pointe sur `C:\Users\<toi>`, donc la config atterrit au bon endroit.
Le script détecte Windows et refuse de lancer l'installeur Linux à sa place.

### Ce que fait le script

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
│   ├── guard-bash.py      refuse quelques commandes catastrophiques
│   ├── guard-bash.sh      trouve l'interpréteur Python (python3 / python / py)
│   └── sync-state.sh      fait converger la mémoire entre machines
└── settings.json          permissions pré-approuvées + branchement des hooks + branchement du hook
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

## Travailler depuis plusieurs machines

Ce qui suit une machine à l'autre, et par quel mécanisme :

| Quoi | Mécanisme | Mis en place par |
| --- | --- | --- |
| Code | git | toi |
| Config, règles, hooks | ce dépôt + `install.sh` | le kit |
| Skills et plugins | sync via le compte claude.ai | Claude Code, actif par défaut |
| Historique des sessions, consultable | réglage `autoUploadSessions` | le kit |
| Piloter une machine à distance | Remote Control | à activer, voir plus bas |
| **Mémoire automatique** | `hooks/sync-state.sh` | le kit |

### La mémoire automatique

C'est ce que Claude retient de lui-même au fil des sessions : tes préférences, les
corrections que tu lui donnes, le contexte d'un projet qu'il ne peut pas déduire du code.
Elle vit dans `~/.claude/projects/<projet>/memory/` et elle est **machine-locale par
conception** — rien dans Claude Code ne la partage. D'où ce script.

Configure-le sur chaque machine, avec un dépôt **privé** (il contient tes notes de
travail) :

```bash
~/.claude/hooks/sync-state.sh init git@github.com:<toi>/claude-memory.git
```

Ensuite c'est automatique : le hook `SessionStart` synchronise au démarrage, le hook
`Stop` renvoie à la fin. Rien à lancer à la main.

Une passe fait, dans cet ordre : local → dépôt, commit, fusion avec le distant,
dépôt → local, push. Les deux sens dans la même opération, sinon un `pull` écraserait un
travail local pas encore poussé.

**Conflits.** Le `.gitattributes` posé par `init` déclare `*.md merge=union` : quand deux
machines ont modifié le même fichier, les deux versions sont conservées. Ça duplique
parfois une ligne, ça ne perd jamais rien — et Claude nettoie son index à la session
suivante.

**Hors ligne.** Un distant injoignable n'interrompt rien : le travail local est commité
et part à la synchro suivante. Le script sort toujours en 0 ; il ne peut pas casser une
session.

Vérifier l'état à tout moment :

```bash
~/.claude/hooks/sync-state.sh status
```

### Les transcripts de conversation

**Exclus par défaut.** Ce sont tes sessions en texte intégral : volumineuses, et elles
contiennent tout ce que tu as tapé. Pour les inclure malgré tout :

```bash
export CLAUDE_KIT_SYNC_TRANSCRIPTS=1        # dans ton .zshrc / .bashrc
export CLAUDE_KIT_MAX_TRANSCRIPT_KB=2048    # plafond par fichier, 2 Mo par défaut
```

À savoir avant de l'activer : un transcript rapatrié sur l'autre machine y devient
reprenable avec `claude --resume`. C'est le seul moyen d'y arriver — les sessions
remontées par `autoUploadSessions` sont **consultables mais pas reprenables**.

### `autoUploadSessions`

Le kit active ce réglage : tes sessions locales sont mirroitées vers claude.ai, donc
visibles depuis n'importe quelle machine et depuis le web. C'est de la consultation, pas
du pilotage. Pour le désactiver :

```json
{ "autoUploadSessions": false }
```

### Remote Control

C'est ce qui permet à une session de parler à une autre, y compris entre machines. Une
fois lancé sur une machine, ses sessions deviennent joignables depuis tes autres sessions
et depuis claude.ai/code.

```bash
claude remote-control          # ponctuel
```

Pour l'avoir à chaque démarrage, ajoute `"remoteControlAtStartup": true` à
`~/.claude/settings.json`. Le kit ne l'active pas d'office : ça ouvre ta machine au
pilotage à distance, c'est une décision à prendre en connaissance de cause.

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
./tests/test_sync_state.sh           # synchro entre deux machines simulées
./install.sh --dry-run --no-cli --prefix /tmp/essai
```

Le test de synchro monte un vrai dépôt git et deux `CLAUDE_CONFIG_DIR` distincts, puis
vérifie les deux sens de propagation, la fusion de deux écritures concurrentes sur le
même fichier, et le comportement quand le distant est injoignable.

## Limites

- L'installation demande un accès au shell de la machine cible : elle se lance **depuis
  cette machine**. Une session Claude Code dans le cloud tourne dans un conteneur isolé
  et ne peut rien installer sur ton poste.
- Le garde-fou et la fusion des réglages ont besoin de Python 3.7+. macOS le fournit avec
  les Command Line Tools (`xcode-select --install`) ; sur Windows, installe-le depuis
  python.org. Sans lui, la fusion est ignorée et le script dépose ses réglages dans
  `settings.json.kit-new`.
- Sur Windows **sans** Git for Windows, les hooks sont exécutés par PowerShell et les
  scripts `.sh` de ce kit ne se lancent pas. C'est la raison de la recommandation.
- La synchro de mémoire porte sur `~/.claude/projects/*/memory/`. Elle ne transporte ni
  les plugins installés localement, ni les credentials, ni l'historique du shell.
- `~/.claude/` contient aussi des données gérées par Claude Code. Le script ne touche
  qu'aux chemins listés plus haut.
