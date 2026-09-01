# Git

## Branches

- Une branche par sujet, nommée `<type>/<sujet-court>` : `feat/`, `fix/`, `refactor/`,
  `chore/`, `docs/`.
- Jamais de commit direct sur `main` ou `master`. Si je suis dessus, crée la branche d'abord.
- Rebase sur la branche de base plutôt que de laisser une branche dériver pendant des jours ;
  sur une branche partagée avec quelqu'un d'autre, merge au lieu de rebaser.

## Commits

- Un commit = un changement cohérent. Ne mélange pas un renommage massif et un correctif.
- Sujet à l'impératif, en anglais, sous 72 caractères, sans point final :
  `add retry to the upload worker`, pas `Added retries.`
- Le corps explique le *pourquoi*, pas le *quoi* — le diff dit déjà le quoi.
- Ne commit jamais de fichier généré, de lockfile modifié à la main, de `.env`, ni de
  fichier de plus de quelques Mo sans me demander.

## Avant de pousser

- `git status` doit être propre de tout fichier non voulu.
- Relis `git diff --staged` en entier avant le commit.
- Les vérifications rapides du dépôt passent (lint, typecheck, tests du module touché).

## Pull requests

- Titre : même règle que le sujet de commit.
- Description : ce que ça change, pourquoi, et comment le vérifier. Pas de pavé généré.
- Ouvre en brouillon tant que la CI n'est pas verte.
