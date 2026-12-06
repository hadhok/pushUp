# PushUp — application iOS de pompes

Spécifications complètes : [SPECS.md](SPECS.md).

## État : étape 0 — prototype de détection

Ce prototype valide le cœur de l'app : **compter les pompes avec la caméra, en mode Profil, et vérifier la forme.**

```
PushUpCore/          Package Swift indépendant de l'interface
  Sources/PushUpCore/
    Geometry.swift           angles, inclinaison, écart à une droite
    BodyPose.swift           points du corps, PoseFrame
    OneEuroFilter.swift      lissage des points (filtre One-Euro)
    ProfileAnalyzer.swift    choix du côté visible, angle du coude, alignement, inclinaison
    RepCounter.swift         machine à états + validation de la forme + score (§5.5–5.6)
    PushUpPipeline.swift     lissage → analyse → comptage
    SessionStatus.swift      texte d'état affiché
    VisionPoseDetector.swift Vision (VNDetectHumanBodyPoseRequest) → PoseFrame (Apple uniquement)
  Sources/PushUpBench/       banc de test : vidéos annotées → précision du comptage (macOS)
  Tests/PushUpCoreTests/     tests unitaires sur données synthétiques
PushUpApp/           App iOS (SwiftUI), projet généré par XcodeGen
bench/               manifeste d'exemple pour le banc de test (les vidéos ne sont pas versionnées)
```

### Lancer l'app sur un iPhone

Prérequis : un Mac avec **Xcode 16 ou plus récent** (App Store), qui demande macOS 14.5 ou plus, et un iPhone sous iOS 18.

```bash
git clone https://github.com/hadhok/pushup.git
cd pushup
git checkout claude/busy-rubin-yy4xwe
open PushUpApp/PushUp.xcodeproj
```

Le projet Xcode est généré automatiquement par la CI à partir de `PushUpApp/project.yml` : XcodeGen n'est pas
nécessaire sur votre Mac (seulement pour modifier `project.yml` en local).

Dans Xcode : cible **PushUp** > *Signing & Capabilities* > choisir votre équipe (un compte Apple gratuit suffit),
brancher l'iPhone, le sélectionner en haut de la fenêtre, puis ▶︎. Sur l'iPhone, il faut activer le *Mode développeur*
(Réglages > Confidentialité et sécurité) et faire confiance au certificat (Réglages > Général > VPN et gestion de l'appareil).

Utilisation :
1. Posez l'iPhone **debout au sol, de profil**, à 1,5–2,5 m (portrait ou paysage). Tout le corps doit être visible.
2. Mettez-vous en planche, **bras tendus**, et tenez 1 s → « C'est parti ».
3. Faites vos pompes. Chaque pompe validée est annoncée ; une pompe non comptée est signalée avec la raison.
4. Le menu ⚙︎ permet de changer la sévérité (souple / standard / stricte) et d'afficher les infos de débogage (angles en direct, images/s).

### Tests unitaires

```bash
swift test --package-path PushUpCore      # macOS ou Linux
```

### Banc de test sur vidéos (§10.1)

1. Filmez des séries avec l'app Appareil photo (de profil, comme pour l'app) et comptez les pompes valides à la main.
2. Placez les vidéos dans `bench/videos/` et décrivez-les dans `bench/manifest.json` (voir `bench/manifest.example.json`).
3. Lancez :

```bash
swift run --package-path PushUpCore -c release pushup-bench bench/manifest.json --csv bench/out
```

Le banc affiche, pour chaque vidéo, le nombre attendu / compté, puis la précision globale (objectif : ≥ 95 %).
L'option `--csv` écrit, image par image, les angles, la phase et les événements : pratique pour comprendre une erreur
et ajuster les seuils (`RepCounter.Config`, `Strictness.thresholds`).

Vidéos utiles à collecter : profil gauche / droite, portrait / paysage, plusieurs distances, lumière du jour et du soir,
vêtements amples, pompes partielles, dos creux, fesses hautes, genoux au sol, et des séquences **sans** pompes
(s'asseoir, se relever, s'approcher du téléphone) pour vérifier l'absence de faux positifs.

### Intégration continue

`.github/workflows/ios.yml` exécute les tests du package (Linux et macOS), compile le banc de test et compile l'app
pour le simulateur iOS à chaque modification.

### Limites connues du prototype

- Mode Profil uniquement (le mode Face viendra à l'étape 4).
- Pas encore de séance structurée, d'historique ni de programme (étapes 1 et 2).
- Les seuils sont ceux des specs ; ils doivent être ajustés avec le banc de test sur de vraies vidéos.
- L'app est compilée en mode de langage Swift 5 pour le prototype (le package `PushUpCore` est en Swift 6).
