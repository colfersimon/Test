<!--
  Gabarit de CLAUDE.md pour un projet. Copie-le à la racine du dépôt, puis remplace
  chaque section par la réalité du projet et supprime ce qui ne s'applique pas.

  À garder : ce que Claude ne peut PAS déduire du code — commandes exactes, pièges,
  décisions d'architecture, conventions qui s'écartent des défauts des outils.
  À retirer : l'arborescence des dossiers, la liste des dépendances, tout ce qu'un
  `ls` ou un `package.json` dit déjà.

  Vise moins de 200 lignes : au-delà, l'adhérence baisse. Les instructions qui ne
  concernent qu'une partie du code vont dans .claude/rules/ avec un `paths:` en
  frontmatter, pour ne se charger que sur les fichiers concernés.

  Ces commentaires HTML sont retirés du contexte : ils ne coûtent rien à Claude.
-->

# <Nom du projet>

<Une ou deux phrases : ce que fait ce projet, et pour qui.>

## Commandes

| But | Commande |
| --- | --- |
| Installer | `<npm ci \| pnpm install \| uv sync>` |
| Lancer en dev | `<...>` |
| Tests | `<...>` |
| Un seul test | `<...>` |
| Lint | `<...>` |
| Typecheck | `<...>` |
| Build | `<...>` |

## Avant de proposer un changement

- `<la commande de vérification rapide, ex. npm run check>` doit passer.
- <Autre condition propre au projet.>

## Conventions

- <Une convention que le code respecte et qu'un nouvel arrivant enfreindrait.>
- <Une décision d'architecture et sa raison.>

## Pièges

- <Ce qui a déjà cassé la CI ou fait perdre une heure à quelqu'un.>
- <Un fichier généré à ne jamais éditer à la main, et la commande qui le régénère.>
