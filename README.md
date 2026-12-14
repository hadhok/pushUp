# PushUp — application iOS de pompes

Spécifications complètes : [SPECS.md](SPECS.md).

## État : étapes 0, 1 et 2

- **Étape 2 — programmes et rappels** : *Profil › Programme* (objectif en pompes d'affilée, jours d'entraînement,
  niveau de départ par un test ou par votre maximum, séances guidées de 5 séries avec repos chronométrés et coach
  vocal, ressenti après la séance, adaptation automatique, tests de contrôle). *Réglages › Rappels* : rappels à heure
  précise (jours au choix, sautés si l'objectif est atteint) et rappels de lieu (en arrivant ou en partant d'un lieu
  choisi sur la carte ou par adresse).
- **Programme calculé sur votre maximum** : chaque séance = 4 séries sous le maximum (45–70 %) puis une série
  jusqu'au bout (70–90 % minimum), sur un cycle de 3 séances d'intensité croissante. La série jusqu'au bout relève
  le maximum estimé dès qu'elle le dépasse ; un cycle réussi l'augmente de 7 % (5 % passé 40 pompes, 4 % passé 70 :
  les progrès ralentissent avec le niveau). Toujours au moins 48 h entre deux séances, quels que soient les jours cochés.
  Objectif à portée : séance légère d'affûtage (3 séries à 45 %), 3 jours de repos complet, puis test final.
  Rappel d'équilibre : un exercice de tirage (rowing inversé, élastique) à chaque séance.
  Ressenti : *Facile* + série max ≥ 120 % → on saute une séance ; *Difficile* → on refait la séance (2 fois de suite :
  +15 s de repos) ou, en cas d'échec, on recule tout de suite ; les pompes mesurées priment sur le ressenti.
  Repos : 1 min jusqu'à 20 pompes, +15 s par tranche de 15 (2 min max). Test de contrôle toutes les 6 séances.
  Option *Mini-séries les jours de repos* (Profil › Programme) : 2 séries faciles de ≈ 40 % du maximum, qui
  s'arrêtent à l'objectif (méthode « grease the groove », facultative car peu étudiée).
- **Compte à rebours, jokers, widget** : « Mettez-vous en place… 3, 2, 1 » avant de compter (désactivable dans
  *Profil › Avancé*) ; la pastille de série montre les jokers (1 gagné tous les 7 jours, 2 au plus, utilisés tout
  seuls un jour manqué) et les jours protégés ; widget *Aujourd'hui* (petit, moyen, écran verrouillé). Le widget
  lit les données via le groupe d'apps `group.fr.pushup.app` : compte Apple Developer payant requis, activé par
  `PUSHUP_APP_GROUP = YES` dans `Config/Local.xcconfig`.
- **Interface simplifiée (décembre 2026)** : 3 onglets (*Aujourd'hui*, *Progrès*, *Profil*). L'Accueil montre
  l'objectif du jour et LA séance à faire (programme ou libre) avec un seul bouton « Commencer ». Avant la première
  séance, une seule question : « Où posez-vous l'iPhone ? » (debout ou à plat), plus l'option « Ne compter que les
  pompes bien faites ». Séance : le chiffre, une phrase d'état, « Série terminée » et un menu « … ». Bilan sur un
  écran (ressenti, badge, analyse repliée). Premier lancement en 3 étapes (objectif, niveau, rappel). Réglages
  techniques rangés dans *Profil › Avancé*.
- **Étape 3 — motivation et analyse** : calibrage automatique du comptage (amplitude apprise et mémorisée par mode,
  avec repli automatique si l'iPhone est placé autrement), Live Activity (écran verrouillé et Dynamic Island :
  compteur, série, compte à rebours du repos), défis (semaine, mois, record) et 33 badges, analyse de fin de séance
  (rythme, fatigue, amplitude, pauses, score de forme) visible aussi dans l'historique. Mode Technique : angle
  « bras tendus » calibré sur la personne et liste des conditions de départ à l'écran.
- **Trois modes de détection** : *À distance* (comptage simple), *Au sol* (iPhone posé sous la tête, caméra avant,
  distance du visage) et *Technique* (seules les pompes bien faites comptent ; exigence réglable dans Réglages).
  Les deux modes caméra « corps » utilisent la gravité (CoreMotion) : portrait ou paysage, le haut de l'image est
  recalculé avant l'analyse. Le panneau de débogage (🐞) affiche la rotation de l'image et la direction du haut.
- **Étape 1 — suivi** : onglets *Aujourd'hui* (objectif du jour, série de jours avec jokers, semaine, lancement d'une
  séance, ajout manuel), *Progrès* (graphiques 14 jours / 12 semaines, records, historique avec suppression) et
  *Réglages* (objectif, rappel quotidien, voix, effacement des données). Données locales (SwiftData).
- **Étape 0 — détection** : voir ci-dessous.

### Détection (étape 0)

Ce prototype valide le cœur de l'app : **compter les pompes avec la caméra.**

Comptage **simple, sans contrôle de la technique** (décision de décembre 2026) : l'app suit la hauteur de la tête et
des épaules ; chaque descente suivie d'une remontée compte pour une pompe. Pas de position imposée : de profil ou de face,
iPhone en portrait ou en paysage. Si l'outil d'Apple ne repère pas la personne à l'horizontale, l'image est pivotée
d'un quart de tour avant une nouvelle tentative.

```
PushUpCore/          Package Swift indépendant de l'interface
  Sources/PushUpCore/
    Geometry.swift           angles, inclinaison, écart à une droite
    BodyPose.swift           points du corps, PoseFrame
    OneEuroFilter.swift      lissage des points (filtre One-Euro)
    ProfileAnalyzer.swift    choix du côté visible, angle du coude, alignement, inclinaison
    MotionRepCounter.swift   comptage simple (hauteur tête/épaules) + SimplePushUpPipeline ← utilisé par l'app
    QuarterTurn.swift        rotation de secours pour la détection
    RepCounter.swift         comptage avec contrôle de la forme (§5.5–5.6), mode Technique
    PushUpPipeline.swift     pipeline avec contrôle de la forme, mode Technique
    FloorPushUpPipeline.swift mode Au sol (taille du visage)
    Program.swift            moteur de programme (maximum estimé, cycle, adaptation, tests)
    GuidedSessionTracker.swift séries et repos d'une séance guidée
    ReminderPlanner.swift    dates des rappels à heure fixe
    SessionAnalysis.swift    analyse de fin de séance
    Achievements.swift       badges et défis
    SessionStatus.swift      texte d'état affiché
    Stats.swift              totaux par jour/semaine, série de jours et jokers, records
    VisionPoseDetector.swift Vision (VNDetectHumanBodyPoseRequest) → PoseFrame (Apple uniquement)
  Sources/PushUpBench/       banc de test : vidéos annotées → précision du comptage (macOS)
  Tests/PushUpCoreTests/     tests unitaires sur données synthétiques
PushUpApp/           App iOS (SwiftUI), projet généré par XcodeGen
  Widgets/           extension WidgetKit (Live Activity)
  Shared/            code commun à l'app et à l'extension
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

**Signature** : l'équipe Apple se règle une fois pour toutes dans `PushUpApp/Config/Local.xcconfig` (fichier non
versionné, qui survit aux régénérations du projet). Pour le créer à partir de votre certificat de développement :

```bash
TEAM=$(security find-certificate -c "Apple Development" -p | openssl x509 -noout -subject | sed -E 's/.*OU ?= ?([A-Z0-9]{10}).*/\1/')
echo "DEVELOPMENT_TEAM = $TEAM" > PushUpApp/Config/Local.xcconfig
cat PushUpApp/Config/Local.xcconfig
```

Évitez de choisir l'équipe dans l'onglet *Signing & Capabilities* : Xcode l'écrirait dans le projet, ce qui crée des
conflits au prochain `git pull`.

Brancher l'iPhone, le sélectionner en haut de la fenêtre, puis ▶︎. Sur l'iPhone, il faut activer le *Mode développeur*
(Réglages > Confidentialité et sécurité) et faire confiance au certificat (Réglages > Général > VPN et gestion de l'appareil).

Deux modes, à choisir dans l'onglet *Aujourd'hui* avant de commencer :
- **À distance** : l'iPhone, posé à 1–2 m, suit la hauteur de la tête et des épaules.
- **Au sol** : l'iPhone est posé à plat sous la tête, écran vers le haut ; la caméra avant mesure la taille du visage
  (il grossit quand on descend). Un accéléromètre ne fonctionnerait pas ici : posé au sol, le téléphone ne bouge pas.

Utilisation :
1. Mode *À distance* : posez l'iPhone pour qu'il voie au moins votre tête et vos épaules (profil ou face, portrait ou paysage).
   Mode *Au sol* : posez-le à plat sous votre visage.
2. Faites vos pompes : le compteur avance à chaque remontée et la voix annonce le nombre.
3. Le bouton 🐞 affiche les infos de débogage (images/s, hauteur de la tête, seuil, rotation utilisée).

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
et ajuster les seuils (`MotionRepCounter.Config`).

Vidéos utiles à collecter : profil gauche / droite, portrait / paysage, plusieurs distances, lumière du jour et du soir,
vêtements amples, pompes partielles, dos creux, fesses hautes, genoux au sol, et des séquences **sans** pompes
(s'asseoir, se relever, s'approcher du téléphone) pour vérifier l'absence de faux positifs.

### Intégration continue

`.github/workflows/ios.yml` exécute les tests du package (Linux et macOS), compile le banc de test et compile l'app
pour le simulateur iOS à chaque modification.

### Limites connues du prototype

- Pas de contrôle de la technique : un mouvement de haut en bas de la tête suffisamment ample est compté.
- Pas encore de séance structurée, d'historique ni de programme (étapes 1 et 2).
- Les seuils sont ceux des specs ; ils doivent être ajustés avec le banc de test sur de vraies vidéos.
- L'app est compilée en mode de langage Swift 5 pour le prototype (le package `PushUpCore` est en Swift 6).

## Installer sans Mac pendant plusieurs semaines (SideStore)

Avec un Apple ID gratuit, une app installée depuis Xcode expire au bout de 7 jours. SideStore la re-signe depuis l'iPhone.
- Le workflow « IPA SideStore » publie `PushUp.ipa` (non signé) sur la release `ipa` à chaque mise à jour :
  https://github.com/hadhok/pushup/releases/download/ipa/PushUp.ipa
- Sur le Mac, `scripts/make-ipa.sh` produit le même fichier dans `build/PushUp.ipa`.
- SideStore installe PushUp comme une app distincte : transférez vos données avec Profil › Mes données › Sauvegarde.

## Version web (sans installation)

Le dossier `docs/` contient une version web de PushUp, publiée par GitHub Pages : https://hadhok.github.io/pushup/
- Aujourd'hui, saisie, programme complet (même moteur que l'app, porté en JavaScript), progrès et calendrier.
- Comptage en touchant l'écran avec le nez, ou par la caméra (détection de posture MediaPipe dans le navigateur).
- Import / export du même fichier de sauvegarde que l'app iPhone (Profil › Mes données).
- Activation : Settings › Pages › « Deploy from a branch », branche `claude/busy-rubin-yy4xwe`, dossier `/docs`.
