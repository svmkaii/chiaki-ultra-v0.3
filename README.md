# Chiaki Ultra v0.3

Variante Windows x64 de [Chiaki-ng v1.10.1](https://github.com/chiaki-ng/chiaki-ng/releases/tag/v1.10.1) pour jouer à distance sur PlayStation. Le dossier local v0.3 comprend la mise à jour v0.3.1.

## Fonctionnement

Chiaki reçoit, décode et affiche le flux de la console, puis renvoie les commandes de la manette. Ultra propose des profils vidéo, un affichage des statistiques et un mode Réactif ×2 qui intercale des images prédites lorsque le rythme du flux le permet. La v0.3.1 améliore la reprise après une perte réseau et donne la priorité aux images réelles quand le décodage prend du retard.

Associer la console depuis les réglages de lecture à distance de la PlayStation, puis sélectionner la console dans l’application. `Ctrl+G` permet de comparer le mode Réactif avec le flux standard. `Ctrl+O` ouvre les mesures et `Ctrl+D` affiche leurs détails.

## Compiler sous Windows

Utiliser le terminal MSYS2 **MINGW64**, dans un dossier de travail au chemin court. Exécuter `bash build.sh` à la racine. Le script récupère les sources amont et leurs dépendances, applique les modifications de `patches/`, compile et prépare le portable. Pour les vérifications Python, lancer `python -m unittest discover -s tests -v`.

Les [notes v0.3](docs/V0.3.md), [notes v0.3.1](docs/V0.3.1.md) et le [guide vidéo](docs/Mode-video.md) décrivent les réglages et mesures. Les mesures simulées caractérisent le pipeline local. La latence manette-écran en partie reste à mesurer.

Les auteurs, notices et conditions de redistribution de Chiaki-ng et des dépendances restent applicables. Voir [la licence](LICENSE.txt) et les [notices](docs/Licences/). Projet indépendant de Sony.
