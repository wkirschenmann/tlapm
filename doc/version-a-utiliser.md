# Version de tlapm à utiliser

La version à utiliser est la tête de la branche **`tlapm-performance-upstream-proposal-v2`** du fork `wkirschenmann/tlapm`. Le dernier commit qui modifie le code est **`e02d8f4`** ; les commits suivants ne touchent que la documentation.

```
git fetch origin tlapm-performance-upstream-proposal-v2
git checkout FETCH_HEAD
```

Par rapport à `5a83b92`, la version précédemment conseillée, elle ajoute le correctif d'arité (`afcc12c`), les derniers commits de l'amont et de la documentation.

**Compilez tlapm avec OCaml 5.5.2**, la version qu'utilisent l'intégration continue et les versions publiées de l'amont. Sur `EngineConcurrentLoopsDlqGuardsEscTheorems_proofs` (1 316 obligations), le pic mémoire de tlapm avec `cc00b90` est de 4,92 Gio avec OCaml 5.5.2, contre 7,10 Gio avec OCaml 5.1, pour le même temps (181 s contre 184 s). Sur `EngineConcurrentAbstractTheorems_proofs` (4 871 obligations), il est de 3,10 Gio contre 4,55 Gio (474 s contre 456 s). Ce sont des mesures uniques, faites sur notre machine. Sur les 349 modules de test, compilés depuis `00f49b7`, les résultats, les entrées des prouveurs et les empreintes sont identiques avec les deux compilateurs.

**Recompilez Zenon depuis cette branche.** L'amont a corrigé un trou de Zenon (tlaplus/tlapm#345) dans les sources de Zenon lui-même. Un ancien binaire Zenon prouve encore le lemme faux du test `issue345_zenon_test`.

## Ce qu'elle contient

Elle contient l'amont `tlaplus/tlapm` jusqu'au commit `342a744` (18 décembre), et 61 commits à nous, écrits au-dessus de `3d9a552` puis fusionnés avec `342a744`. Le tableau `doc/upstream-issues/STATUS.md` de la branche donne, pour chaque commit, son type et l'issue amont qui le couvre.

- **Performance.** Les commits d'optimisation reprennent la série proposée à l'amont : caches, index, partage de l'élaboration, tas mineur de 16 Mo. Sur `EngineConcurrentAbstractLiveEscReturnTheorems_proofs`, le chargement prenait 515 s et 12,5 Go avec `c9927bb`. Avec `7c83411`, il prend 35 s et 1,5 Go, selon votre mesure. Sur notre machine, pour le chargement seul du même module, les commits suivants ramènent le temps de 18-19 s avec `7c83411` à 10-13 s avec `1e037fb`, pour environ 660 Mo. Le dernier commit de performance, `cc00b90`, accélère la phase de preuve : sur notre machine, avec OCaml 5.1 et une mesure par module, `EngineConcurrentLoopsDlqGuardsEscTheorems_proofs` passe de 208 s et 7,87 Gio à 176 s et 7,11 Gio, et `EngineConcurrentAbstractTheorems_proofs` de 615 s et 4,94 Gio à 396 s et 4,55 Gio. Les deux commits suivants, `ab445e3` et `ed1c785`, accélèrent encore la préparation des obligations sans changer ce qui est donné aux prouveurs. Avec OCaml 5.5.2, sur notre machine et le même jour, avec deux mesures par version dans un ordre alterné, `EngineConcurrentAbstractTheorems_proofs` passe de 736 s et 782 s à 415 s et 350 s, et `EngineConcurrentLoopsDlqGuardsEscTheorems_proofs` de 302 s et 293 s à 158 s et 162 s ; le pic mémoire de tlapm ne change pas (3,1 Gio et 4,9 Gio). Ce jour-là, la version précédente a mis plus longtemps que la veille (474 s et 181 s). Rapportée aux temps de la veille, la nouvelle version ne gagnerait qu'environ 12 % : le gain dépend de l'état de la machine. Les deux commits suivants, `5426aca` et `e02d8f4`, évitent de recopier les nœuds que les parcours de l'arbre ne modifient pas, sans changer non plus ce qui est donné aux prouveurs. Avec OCaml 5.5.2, sur notre machine et avec une mesure par version, `EngineConcurrentAbstractTheorems_proofs` passe de 362 s et 3,1 Gio à 248 s et 2,8 Gio, et `EngineConcurrentLoopsDlqGuardsEscTheorems_proofs` de 158-162 s et 4,9 Gio à 141 s et 4,5 Gio ; les mots promus au tas majeur sur Abstract passent de 8,3 à 3,8 milliards.
- **Corrections, en attendant l'amont.** Chacune est marquée comme locale dans son commit et son commentaire. Quand l'amont aura corrigé, on supprimera la nôtre et on prendra la sienne :
  - `80f183f` : les prouveurs arrêtés pour dépassement de temps reçoivent SIGTERM au lieu de SIGHUP. Sous `nohup`, ils ne survivent plus à leur délai. Voir tlaplus/tlapm#351.
  - `7c83411` : l'afficheur ne plante plus sur un opérateur primé appliqué à des arguments (« Cannot print this »). Voir tlaplus/tlapm#375.
  - `44c2114` : un LAMBDA temporel n'est plus transmis aux prouveurs, qui pouvaient s'en servir pour instancier un lemme sur `NEW F(_)` et prouver des théorèmes faux.
  - `06c1c51` : l'ordre des arguments des formules temporelles ne dépend plus de l'ordre de déclaration des variables, qui permettait de prouver des théorèmes faux. Voir tlaplus/tlapm#376. Ce commit corrige aussi le test `issue310_enabled_binder_order_stest`, que l'amont classe comme bug connu (tlaplus/tlapm#310).
  - `afcc12c` : un symbole temporel n'est plus émis avec deux arités différentes. Zenon ne plante plus (« prove.ml, line 215 ») et z3 ne rejette plus le fichier. Le cas se produit aussi sur le test amont `issue310_bound_var_capture_stest`.
  - `5a83b92` : correctif interne du calcul des niveaux, sans effet observable. Il n'est pas remonté en amont.

Le statut de chaque obligation est identique à celui obtenu avec l'amont `342a744`, sauf pour les obligations touchées par ces corrections.

## Bilan des optimisations

Les optimisations sont terminées avec `e02d8f4`. Les gains restants demanderaient de restructurer le code pour une dizaine de pour cent sur un seul des deux modules.

Temps total et pic mémoire de tlapm, sur notre machine, avec OCaml 5.5.2. Les mesures d'une même colonne ont été faites dans la même série ; d'une série à l'autre, le temps d'une même version varie de 10 à 65 %.

| Version | `EngineConcurrentAbstractTheorems_proofs` | `EngineConcurrentLoopsDlqGuardsEscTheorems_proofs` |
|---|---|---|
| `cc00b90` | 736 s et 782 s (474 s la veille) ; 3,1 Gio | 302 s et 293 s (181 s la veille) ; 4,9 Gio |
| `ed1c785` | 415 s et 350 s ; 3,1 Gio | 158 s et 162 s ; 4,9 Gio |
| `e02d8f4` | 248 s (362 s pour `ed1c785` dans la même série) ; 2,8 Gio | 141 s ; 4,5 Gio |

Sur `e02d8f4`, des mesures plus tardives donnent de 243 à 290 s pour Abstract et de 138 à 153 s pour Dlq, selon la charge de la machine.

Où passe encore le temps, sur Abstract avec `e02d8f4` (profil perf et memprof) :
- le ramasse-miettes prend 39 % du temps, contre 54 % avant `e02d8f4` ;
- la substitution prend environ 12 % ;
- la première source de données promues au tas majeur (33 %) est le dépliage des définitions, refait à partir du milieu du contexte quand un `BY DEF` change la visibilité d'une définition. Une obligation sur quatre est concernée.

Essais mesurés puis abandonnés :
- **Cache de 16 contextes pour le dépliage et la normalisation.** Abstract passe de 250 s à 221 s, mais le pic de tlapm monte de 2,80 à 3,41 Gio. Dlq ne gagne rien (138 s) et son pic monte de 4,51 à 4,65 Gio. Avec 2, 4 ou 8 contextes, le gain et le surcoût mémoire baissent ensemble.
- **Tas mineur de 64 Mo au lieu de 16 Mo.** Sur deux mesures alternées, Abstract passe de 280 à 271 s en moyenne et Dlq de 150 à 138 s, un écart du même ordre que la variation entre mesures. Le pic ne change pas. On peut l'essayer avec `OCAMLRUNPARAM=s=8M`.
- **`space_overhead` à 200.** Abstract passe de 362 à 402 s et le pic de 3,09 à 3,46 Gio.

Taille des changements : par rapport à l'amont `342a744`, la branche ajoute 2 749 lignes et en retire 412 dans 45 fichiers de `src` et `lsp`, plus 100 lignes de tests.

## Validation

- Suite officielle de l'amont, sur `e02d8f4`, avec ses deux lanceurs : 298/298 tests réussis avec Zenon recompilé depuis la branche, et les 152 tests de soundness réussis (dont 9 bugs connus de l'amont et non corrigés, qui prouvent toujours leur théorème faux, comme attendu).
- Sur `e02d8f4`, les 349 modules de test et les 102 tests de la suite actuelle qui manquaient à cette liste donnent les mêmes entrées aux prouveurs et les mêmes empreintes que `cc00b90`, avec les oracles des caches activés : aucune incohérence. Les seules sorties différentes sont des chemins, des numéros de ligne, et le motif d'échec de Zenon sur `everythingisafcn_test` (limite mémoire ou délai, selon la charge de la machine).
- Comparaison avec l'amont `342a744`, obligation par obligation, sur les 349 modules de test : seul le statut du test #310 corrigé diffère. Le motif d'échec de neuf tests `issue355_substitutivity_*`, en échec dans les deux versions, change : « Unexpected Lambda constructor » devient « timeout » ou « Operator-valued expression is not supported here ».

## Ce que ça change en pratique

- **Empreintes.** Le codage des obligations temporelles qui contiennent des variables libres change, donc leurs empreintes aussi. Ces obligations seront recalculées une fois, au premier passage.
- **Preuves qui pourraient échouer.** Une preuve qui passait grâce à l'un des trous corrigés échouera désormais. C'est voulu : cette preuve n'était pas valide. Si cela arrive, faites-nous remonter le cas.
- **Ancienne version.** La branche `tlapm-performance-upstream-proposal` (`c9927bb`) reste en place et ne sera pas modifiée. Elle prouve des théorèmes faux que la nouvelle version refuse : elle ne doit plus servir de référence.

## Mise à jour depuis l'amont

À la prochaine mise à jour, on rebase nos commits sur la nouvelle tête de l'amont, dans une nouvelle branche. Si le rebase ne passe pas proprement, on réécrit les changements depuis zéro au-dessus de l'amont, au lieu de résoudre les conflits commit par commit. Un suivi de l'amont tourne tous les deux jours ; il signale les commits qui touchent nos fichiers et les correctifs locaux à retirer.

## Limites connues, non corrigées dans cette version

Ces limites existent aussi dans l'amont.

- Un lemme temporel ne s'applique que si l'appelant utilise les mêmes noms de variables liées que le lemme, y compris sous ENABLED. Contournements : reprendre les noms du lemme, passer par des définitions cachées et `PTL`, ou `ExpandENABLED DEF …`.
- `BY ENABLEDaxioms` ne reconnaît que certaines formes. Il échoue sur une conjonction en liste à puces sous ENABLED, sur trois conjoints, sous `\A` ou `=>`, et avec `=` au lieu de `<=>`. La forme infixe passe. Contournements : prouver la forme infixe, puis passer à la forme à puces par `ENABLEDrules DEF …` ; ou `ExpandENABLED DEF …`.
