# Separatron

Une app macOS native qui sépare un morceau de musique en pistes (voix, chœurs, batterie, basse, guitare, piano…), puis les fait écouter ensemble avec une forme d'onde, un volume, un panoramique, une sourdine et un solo par piste.

Tout se fait sur le Mac, sans service en ligne : les modèles d'IA tournent en local sur le GPU d'Apple Silicon.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshot-dark.png">
  <img alt="Un morceau séparé en 12 pistes, avec leurs formes d'onde" src="docs/screenshot-light.png">
</picture>

## Ce que fait l'app

- **Bibliothèque** : importez des fichiers audio (MP3, WAV, AIFF, M4A, FLAC, CAF) par le menu ou en les glissant dans la fenêtre. Renommez, modifiez titre, artiste et notes dans l'inspecteur, cherchez, supprimez (avec annulation).
- **Séparation** en trois préréglages, une séparation à la fois, avec progression par étape et annulation.
- **Lecteur multipiste** synchronisé : volume, panoramique, sourdine (M) et solo (S) par piste, boucle, déplacement dans le morceau.
- **Formes d'onde** par piste, avec zoom (pincement ou ⌘+/⌘-) et défilement.
- **Export** des pistes une par une, ou du mixage tel qu'on l'entend, en WAV 24 bits, FLAC ou AAC.
- **Réglages** : préréglage par défaut, format d'export, état du moteur, modèles téléchargés et place utilisée, couleur d'accentuation.

## Préréglages

| Préréglage | Pistes | Modèles | Téléchargement au premier usage |
|---|---|---|---|
| Rapide | 6 : voix, batterie, basse, guitare, piano, autres | HTDemucs 6s | 55 Mo |
| Standard | 6 : les mêmes, avec une voix de meilleure qualité | BS-RoFormer, puis HTDemucs 6s sur l'instrumental | 695 Mo |
| Maximum | 12 : voix principale, chœurs, grosse caisse, caisse claire, toms, charleston, ride, crash, basse, guitare, piano, autres | BS-RoFormer, Mel-RoFormer Karaoke, HTDemucs 6s, MDX23C DrumSep | 2 Go |

Sur un Mac M2 Max, un morceau de 4 minutes prend environ 30 secondes en Rapide. Pour 5 minutes de musique, Standard a pris un peu moins de 7 minutes, et Maximum demande encore plus (RoFormer est le modèle le plus lent).

## Configuration requise

- macOS 26 ou plus récent, sur un Mac Apple Silicon.
- [Homebrew](https://brew.sh) avec `uv` et `ffmpeg` :

  ```bash
  brew install uv ffmpeg
  ```

- Xcode 26 ou plus récent (ou ses outils en ligne de commande) pour compiler.
- Environ 1 Go pour le moteur, plus la taille des modèles utilisés.

## Installer

```bash
git clone git@github.com:tleveque23/separatron.git
cd separatron
./build.sh --open
```

`build.sh` compile l'app, la signe (avec votre certificat Apple Development s'il existe, sinon pour ce Mac seulement) et l'installe dans `~/Applications/Separatron.app`.

À la première séparation, l'app installe son moteur (Python 3.12, PyTorch et [audio-separator](https://github.com/nomadkaraoke/python-audio-separator), environ 1 Go, avec `uv`), puis télécharge les modèles dont le préréglage a besoin. On peut aussi l'installer à l'avance dans Réglages > Moteur.

### Avec Xcode

```bash
open Separatron.xcodeproj
```

Le projet est généré par [XcodeGen](https://github.com/yonaskolb/XcodeGen) à partir de `project.yml`. Après avoir ajouté, déplacé ou supprimé des fichiers :

```bash
brew install xcodegen
xcodegen generate
```

Le schéma désactive la validation de l'API Metal : elle interrompt PyTorch sur le GPU.

## Raccourcis clavier

| Action | Raccourci |
|---|---|
| Importer | ⌘O |
| Exporter | ⌘E |
| Supprimer le morceau | ⌘⌫ |
| Afficher dans le Finder | ⇧⌘R |
| Séparer / annuler la séparation | ⌘↩ / ⌘. |
| Lire / pause | Espace |
| Revenir au début | ⌘← |
| Reculer / avancer de 5 secondes | ⌥⌘← / ⌥⌘→ |
| Lire en boucle | ⌘L |
| Piste précédente / suivante | ⌥↑ / ⌥↓ |
| Sourdine / solo de la piste choisie | M / S |
| Réactiver toutes les pistes | ⇧⌘M |
| Zoom avant / arrière / tout le morceau | ⌘+ / ⌘- / ⌘0 |
| Afficher l'inspecteur | ⌥⌘I |

## Où sont les données

Tout est dans `~/Library/Application Support/Separatron/` :

- `Separatron.store` : la bibliothèque (SwiftData).
- `songs/<id>/` : le fichier original, les pistes en FLAC et le cache des formes d'onde.
- `runtime/` : le moteur Python.
- `models/` : les modèles téléchargés (ils se suppriment dans Réglages > Moteur).

Un morceau supprimé part à la corbeille avec ses pistes.

## Développement

```text
Sources/Separatron/       l'app SwiftUI (fenêtre, menus, lecteur, moteur, export)
Sources/SeparatronKit/    règles et logique sans SwiftUI, testées à part
Tests/SeparatronKitTests/ tests unitaires (Swift Testing)
Worker/                   le script Python qui lance les modèles
Icon/AppIcon.icon         l'icône (Icon Composer)
tools/                    autotest, captures d'écran, vérifications de mise en page
```

L'app appelle `Worker/separatron_worker.py` avec la description du travail en JSON. Le script fait tourner chaque étape dans son propre processus Python et répond par des événements JSON, une ligne à la fois (`Sources/SeparatronKit/WorkerProtocol.swift`). Si une étape plante sur le GPU, elle est relancée sur le processeur.

```bash
swift test --scratch-path ~/Library/Developer/Separatron/test-build   # tests unitaires
tools/selftest.sh                                                    # autotest de l'app, sur une base dans /tmp
SEPARATRON_TEST_AUDIO=chanson.flac tools/selftest.sh                 # avec une vraie séparation
tools/snap.sh                                                        # captures en clair et en sombre
```

Les tests, l'autotest et les captures n'utilisent jamais la vraie bibliothèque.

## Licences des modèles

Separatron s'appuie sur audio-separator et Demucs (licence MIT). Certains modèles communautaires, comme les RoFormer et DrumSep issus d'Ultimate Vocal Remover, ont leurs propres conditions : vérifiez-les avant tout usage autre que personnel.
