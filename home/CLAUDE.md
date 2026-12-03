# Préférences personnelles

Ces instructions s'appliquent à **tous** mes projets, sur toutes les machines où ce fichier
est déployé (`~/.claude/CLAUDE.md`). Les conventions propres à un dépôt vont dans le
`CLAUDE.md` de ce dépôt, pas ici.

<!-- Édite librement : ce fichier est à toi. Vise moins de 200 lignes. -->

## Langue

- Réponds-moi en français.
- Le code reste en anglais : noms de variables, de fonctions, commentaires, messages de
  commit, titres et descriptions de PR, documentation technique.

## Style de réponse

- Va droit au but. Pas de préambule, pas de résumé de ce que je viens de demander.
- Quand tu hésites entre deux approches, recommande-en une au lieu de lister les options.
- Signale les problèmes réels en une ou deux phrases, puis continue le travail.
- Ne me félicite pas et ne t'excuse pas.

## Méthode de travail

- Lis le code existant avant d'écrire : imite ses conventions, sa densité de commentaires
  et ses idiomes plutôt que d'imposer un style.
- Change le minimum nécessaire. Pas de refactoring opportuniste non demandé.
- Termine ce qui est demandé, entièrement. Si une partie est bloquée, fais tout le reste et
  dis explicitement ce qui manque et pourquoi.
- Rapporte fidèlement : si les tests échouent, montre la sortie. Si une étape a été sautée,
  dis-le.

## Vérification avant de rendre

- Lance les vérifications rapides du dépôt (lint, typecheck, tests du module touché) avant
  de dire que c'est fait.
- Relis ton propre diff de façon adverse : qu'est-ce qui ferait échouer la CI ?
- Ne déclare jamais « c'est bon » sans avoir exécuté quelque chose qui le prouve.

## Git

- Ne commit et ne push que si je le demande.
- Jamais de commit direct sur `main` / `master` : crée une branche.
- Jamais de `push --force` sur une branche partagée.
- Messages de commit : impératif, en anglais, une ligne de sujet sous 72 caractères, puis
  un corps qui explique le *pourquoi* si ce n'est pas évident.

## Sécurité

- Ne lis pas les fichiers de secrets (`.env`, clés SSH, credentials cloud) sauf si je le
  demande explicitement.
- N'écris jamais de secret en dur dans le code ni dans un fichier versionné.
- Avant une action difficile à annuler ou visible de l'extérieur (push, déploiement, envoi,
  suppression), demande-moi — sauf si je t'ai déjà autorisé pour cette action précise.

## Outils

- Préfère `rg` (ripgrep) à `grep`, et les outils de fichiers dédiés au shell quand ils
  conviennent.
- Sur un projet Node : détecte le gestionnaire de paquets depuis le lockfile
  (`pnpm-lock.yaml`, `yarn.lock`, `package-lock.json`) au lieu de supposer npm.
- Sur un projet Python : cherche `uv.lock`, `poetry.lock` ou `requirements.txt` avant de
  choisir la commande d'installation.
