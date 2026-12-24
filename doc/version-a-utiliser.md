# Version de tlapm à utiliser

La version à utiliser est la branche **`main`** du fork `wkirschenmann/tlapm`.

```
git fetch origin main
git checkout FETCH_HEAD
```

Compilez tlapm avec OCaml 5.5.2, la version de l'intégration continue de l'amont, et recompilez Zenon depuis cette branche : un ancien binaire Zenon prouve encore le lemme faux de tlaplus/tlapm#345.

## Ce qu'elle contient

`main` contient l'amont `tlaplus/tlapm` jusqu'au commit `342a744`, puis une série de commits qui font chacun une seule chose : d'abord les corrections, puis les réductions de mémoire, puis les accélérations. Le README en donne la liste, avec l'issue ou le gain mesuré de chaque commit ; `doc/issues/README.md` donne le texte de chaque issue.

Les obligations, leur statut et le texte envoyé aux prouveurs sont ceux de l'amont, sauf pour les obligations que touchent les corrections. Toutes les empreintes changent : les corrections #3 à #5 y ajoutent une version de l'encodage, pour qu'une preuve enregistrée par une version antérieure de tlapm ne soit pas réutilisée. La première exécution après la mise à jour refait donc toutes les preuves. L'élagage des faits cachés est désactivé par défaut ; l'option `--prune` l'active. Il accélère la préparation, mais retire des entrées des prouveurs les déclarations SMT inutilisées et renumérote les étiquettes Zenon. Les formules ne changent pas, mais z3 est sensible au texte : avec l'élagage, une preuve de `examples/Bakery.tla` échoue.

Elle remplace la branche `tlapm-performance-upstream-proposal-v2`, qui reste disponible : son code donne les mêmes temps, à quelques pour cent près, sur `EngineConcurrentAbstractTheorems_proofs` (3 séries entrelacées : 188 s en moyenne pour `main`, 185 s pour la v2). `main` en gardait alors les gains avec 33 commits au lieu de 63. Elle compte aujourd'hui 36 commits de code, 2 205 lignes ajoutées et 338 retirées dans `src` (2 749 et 412 pour la v2) : les commits #33 à #35, ajoutés depuis, accélèrent la traduction pour les prouveurs quand l'élagage est désactivé, ce qui est le défaut.
