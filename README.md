<p align="center">
  <img src="docs/icone.png" width="128" alt="Icône de PerfectDisplay">
</p>

<h1 align="center">PerfectDisplay</h1>

<p align="center">
  App de barre des menus pour macOS qui réunit, écran par écran, la luminosité, la résolution et la recopie.<br>
  Swift · SwiftUI · IOKit · CoreGraphics — macOS 13+, Apple Silicon
</p>

<p align="center">
  <img src="docs/menu.png" width="300" alt="Menu de PerfectDisplay avec l'écran intégré et un écran externe">
</p>

---

## Pourquoi

macOS cache une bonne partie des réglages d'écran : résolutions HiDPI masquées, aucun contrôle de la luminosité
d'un écran externe, résolution perdue à chaque rebranchement. PerfectDisplay regroupe ces réglages dans un seul
panneau, avec un bloc par écran branché.

## Fonctionnalités

| | |
|---|---|
| **Un bloc par écran** | Nom, type (intégré / externe), taille, badge « Principal ». La liste se met à jour toute seule au branchement. |
| **Luminosité de l'écran intégré** | Curseur en direct, relu à chaque ouverture du menu (suit les touches du clavier). |
| **Luminosité et volume DDC/CI** | Pour les écrans externes qui gèrent le DDC/CI : valeurs réelles lues sur l'écran au démarrage, puis envoyées à chaque réglage. Chaque écran a son propre canal, même avec plusieurs écrans externes. |
| **Luminosité logicielle** | Pour les écrans sans DDC/CI : l'image est assombrie par la table de gamma, en respectant le profil de couleur. Valeur mémorisée et réappliquée au démarrage, au branchement et au réveil. |
| **Résolution** | Toutes les résolutions connues de macOS (y compris HiDPI cachées) sur un curseur au format de la dalle, les autres formats dans un menu. |
| **Favoris et résolution préférée** | Jusqu'à 3 favoris par écran. Au rebranchement, PerfectDisplay remet la résolution favorite que macOS a tendance à oublier. |
| **Recopie en un clic** | Affiche l'écran principal sur tous les autres, et inversement. |
| **Ouverture de session** | Se lance au démarrage du Mac (désactivable dans le menu). |

## Points techniques

- **DDC/CI sur Apple Silicon** : envoi et lecture des trames VCP (luminosité `0x10`, volume `0x62`) par
  `IOAVServiceWriteI2C` / `IOAVServiceReadI2C`, avec vérification de la somme de contrôle et mise à l'échelle sur le
  maximum annoncé par l'écran. Les échanges passent par une file série pour ne jamais encombrer le bus I2C.
- **Associer chaque écran à son service DDC** : parcours de l'IORegistry dans l'ordre de l'arbre, puis
  correspondance avec le `CGDirectDisplayID` par le chemin du framebuffer, le fabricant, le modèle et le numéro
  de série. Un écran sans correspondance sûre n'est jamais piloté « au hasard ».
- **API privées isolées** : tout ce qui n'est pas documenté par Apple (IOAVService, DisplayServices, CoreDisplay)
  vit dans `DDC.swift` et `Interne.swift`, chargé dynamiquement quand c'est possible, avec un avertissement sur le
  risque de casse à une mise à jour de macOS. Le reste n'utilise que des API publiques.
- **Interface** : SwiftUI `MenuBarExtra`, modèles `ObservableObject` isolés sur le fil principal, accès matériels
  bloquants déportés hors de l'interface. Lancement à l'ouverture de session par `SMAppService`.
- **Icône** dessinée par code (`Ressources/fabriquer-icone.swift`), avec une version monochrome « template »
  pour la barre des menus.

## Installer

Prérequis : macOS 13 ou plus récent, Mac Apple Silicon, outils de ligne de commande Xcode.

```bash
git clone https://github.com/SLIN-KLA/PerfectDisplay.git
cd PerfectDisplay
./installer-app.command
```

Le script compile la version optimisée, fabrique `PerfectDisplay.app`, la signe pour la machine, l'installe dans
`~/Applications` et la lance. Les fichiers de compilation restent dans `~/Library/Caches/PerfectDisplay`.

## Organisation du code

| Fichier | Rôle |
|---|---|
| `PerfectDisplayApp.swift` | Point d'entrée, menu et vues (blocs d'écran, curseurs, favoris) |
| `Modele.swift` | Modèle de chaque écran et de la liste des écrans |
| `DDC.swift` | DDC/CI : association écran ↔ service, lecture et écriture (API privées) |
| `Interne.swift` | Luminosité de l'écran intégré via DisplayServices (API privée) |
| `Attenuation.swift` | Luminosité logicielle par table de gamma |
| `Resolutions.swift` | Liste et changement des résolutions |
| `Recopie.swift` | Recopie de l'écran principal |
| `OuvertureSession.swift` | Lancement à l'ouverture de session |
| `HiDPI.swift` | Génération de résolutions HiDPI supplémentaires (désactivée, voir Limites) |
| `Icone.swift` | Symbole de la barre des menus |

## Limites connues

- Le DDC/CI dépend de l'écran et du câble : beaucoup d'écrans portables ne le gèrent pas. PerfectDisplay bascule
  alors sur la luminosité logicielle, qui assombrit l'image mais pas le rétroéclairage.
- La génération de résolutions HiDPI supplémentaires (fichier de surcharge dans `/Library/Displays`) a réduit la
  liste de modes lors des tests sur Apple Silicon : elle est retirée du menu en attendant un format fiable.
- Testé sur un MacBook Pro Apple Silicon avec un écran portable USB-C.

## Remerciements

Les idées de [MonitorControl](https://github.com/MonitorControl/MonitorControl) (licence MIT) ont guidé la partie
DDC : ordre de parcours de l'IORegistry, correspondance écran ↔ service et format des trames DDC/CI. Aucun code
n'en est copié.
