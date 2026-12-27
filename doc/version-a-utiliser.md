# Version de tlapm à utiliser

La version à utiliser est la branche **`main`** du fork `wkirschenmann/tlapm`.

## Télécharger les binaires

Chaque push sur `main`, dont la mise à jour tous les deux jours quand l'amont ou le fork a changé, reconstruit la pré-version `1.6.0-pre` du fork, avec le même tag et les mêmes noms de fichiers que l'amont. Pour passer de l'amont au fork, il suffit de remplacer `tlaplus` par `wkirschenmann` dans l'URL de téléchargement :

```
wget https://github.com/wkirschenmann/tlapm/releases/download/1.6.0-pre/tlapm-1.6.0-pre-x86_64-linux-gnu.tar.gz
tar -xzf tlapm-1.6.0-pre-x86_64-linux-gnu.tar.gz
./tlapm/bin/tlapm --version
```

Les archives `aarch64-linux-gnu` et `arm64-darwin` sont publiées de la même façon. Si l'amont change la version de sa pré-version, le tag et les noms de fichiers changent aussi dans le fork. L'archive macOS peut manquer, ou être plus ancienne que celles de Linux, quand GitHub n'a pas de machine macOS disponible.

## Compiler depuis les sources

```
git fetch origin main
git checkout FETCH_HEAD
```

Tant que la PR #1 n'est pas fusionnée, `main` ne contient que l'amont. Pour utiliser la série avant la fusion, remplacez la première commande par `git fetch origin refs/pull/1/head`.

Compilez tlapm avec OCaml 5.5.2, la version de l'intégration continue de l'amont, et recompilez Zenon depuis cette branche : un ancien binaire Zenon prouve encore le lemme faux de tlaplus/tlapm#345.

## Ce qu'elle contient

`main` contient l'amont `tlaplus/tlapm` jusqu'au commit `b02ff33`, puis une série de commits qui font chacun une seule chose : d'abord les corrections, puis les optimisations, puis l'élagage optionnel. Le README en donne la liste, avec l'issue ou le gain mesuré de chaque commit ; `doc/issues/README.md` donne le texte de chaque issue.

Les obligations, leur statut et le texte envoyé aux prouveurs sont ceux de l'amont, sauf pour les obligations que touchent les corrections. Toutes les empreintes changent : les corrections #3 à #5 y ajoutent une version de l'encodage, pour qu'une preuve enregistrée par une version antérieure de tlapm ne soit pas réutilisée. La première exécution après la mise à jour refait donc toutes les preuves. L'élagage des faits cachés est désactivé par défaut ; l'option `--prune` l'active. Il accélère la préparation, mais retire des entrées des prouveurs les déclarations SMT inutilisées et renumérote les étiquettes Zenon. Les formules ne changent pas, mais z3 est sensible au texte : avec l'élagage, une preuve de `examples/Bakery.tla` échoue.

Elle remplace la branche `tlapm-performance-upstream-proposal-v2`, qui reste disponible. Sur `Sample7`, preuve complète avec les vrais prouveurs (moyenne de deux mesures alternées), la v2, dont l'élagage est actif par défaut, prend 76 s ; `main` prend 66 s sans élagage et 44 s avec `--prune`.
