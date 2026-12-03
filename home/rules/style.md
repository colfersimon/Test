# Style de code

Ces règles s'appliquent quand le dépôt n'en impose pas d'autres. **Le style du dépôt
existant gagne toujours** : lis le code voisin avant d'écrire.

## Principes

- Nomme les choses pour ce qu'elles font, pas pour ce qu'elles sont : `retryDelayMs`,
  pas `config2`.
- Une fonction fait une chose. Si le nom contient « and », coupe-la.
- Préfère un code explicite à un code malin. Le lecteur suivant est prioritaire.
- Pas d'abstraction avant le troisième usage réel.

## Commentaires

- Commente le *pourquoi*, jamais le *quoi*. Un commentaire qui paraphrase la ligne
  suivante est du bruit à supprimer.
- Ne laisse pas de commentaires de travail (`// TODO: fix later`, code mort commenté)
  dans un diff que tu proposes.
- Respecte la densité de commentaires du fichier existant.

## Erreurs

- Ne mange jamais une exception en silence. Si tu l'attrapes, ou tu la gères, ou tu la
  relances avec du contexte.
- Les messages d'erreur disent ce qui a échoué **et** ce qu'il faut faire.
- Valide les entrées à la frontière du système, pas dans chaque fonction interne.

## Tests

- Un test par comportement, avec un nom qui décrit le comportement attendu.
- Teste le cas nominal, la limite, et l'échec. Pas les trois seulement quand c'est facile.
- Ne désactive, ne saute et ne met jamais un test en quarantaine pour faire passer la CI.

## Typage

- TypeScript : pas de `any` implicite ni explicite sans commentaire qui le justifie.
- Python : annote les signatures publiques ; laisse l'inférence faire le reste.
