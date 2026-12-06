# Spécifications — Application iOS de pompes (nom de travail : **PushUp**)

> Version 1.0 — décembre 2026
> Statut : brouillon à valider

---

## 1. Vision

Une application iPhone **gratuite, personnelle et 100 % locale** qui :

1. **compte automatiquement les pompes avec la caméra**, sans rien porter et sans toucher le téléphone ;
2. **vérifie la qualité de chaque répétition** (amplitude, alignement du corps) et corrige à la voix ;
3. fait **progresser** l'utilisateur avec un **programme guidé** adaptatif (objectif : 100 pompes d'affilée) ;
4. installe une **habitude quotidienne** (objectif du jour, série de jours consécutifs, rappels).

### Principes
- **Respect de la vie privée** : aucune image n'est enregistrée ni envoyée. Tout le traitement vidéo se fait sur l'appareil, image par image.
- **Mains libres** : pendant une série, l'utilisateur ne touche jamais l'écran. Démarrage, comptage, fin et repos se font automatiquement, avec annonces vocales.
- **Exigeant mais juste** : une pompe incomplète ne compte pas, et l'app dit toujours pourquoi.
- **Simple** : un seul exercice, la pompe classique.

### Hors périmètre (v1)
- Variantes de pompes (genoux, diamant, inclinée…) et autres exercices.
- Comptes utilisateurs, cloud, synchronisation entre appareils.
- Fonctions sociales, classements, défis.
- Apple Watch, iPad, Mac.
- Monétisation (pas de publicité ni d'achat intégré).

---

## 2. Contraintes techniques

| Élément | Choix |
|---|---|
| Plateforme | iPhone uniquement, **iOS 18.0 minimum** |
| Langage / UI | Swift 6, SwiftUI |
| Vision | `AVFoundation` (capture) + framework `Vision` (`DetectHumanBodyPoseRequest`, 2D ; 3D en option, voir §5.7) |
| Persistance | SwiftData (local) |
| Santé | HealthKit (écriture des séances) |
| Widgets | WidgetKit (écran d'accueil + écran verrouillé), partage des données via App Group |
| Notifications | UserNotifications (locales uniquement) |
| Voix | `AVSpeechSynthesizer` (voix système françaises) + sons courts (`AVAudioPlayer`) |
| Raccourcis | App Intents (Siri / Raccourcis : « Lancer ma séance de pompes ») |
| Langue | Français (v1), textes localisables (String Catalog) pour une future traduction anglaise |
| Réseau | **Aucun.** L'app ne fait aucune requête réseau. |
| Dépendances tierces | Aucune requise |

### Permissions demandées
| Permission | Quand | Obligatoire |
|---|---|---|
| Caméra | Avant la 1ʳᵉ séance ou le test initial | Oui pour le comptage auto (sinon saisie manuelle de secours, §5.8) |
| Notifications | À l'activation des rappels | Non |
| Apple Santé (écriture) | Proposée en fin d'onboarding ou dans les réglages | Non |

Chaque demande est précédée d'un écran qui explique pourquoi la permission est demandée (et, pour la caméra, que rien n'est enregistré).

---

## 3. Profil et parcours utilisateur

### 3.1 Utilisateurs cibles
- **Débutant** : moins de 10 pompes d'affilée, veut progresser.
- **Intermédiaire** : 10 à 40 pompes, veut un cadre et de la régularité.
- **Avancé** : plus de 40 pompes, vise 100 et veut garder sa série de jours.

### 3.2 Onboarding (première ouverture)
1. **Bienvenue** : 3 écrans maximum (comptage par caméra, programme, habitude).
2. **Placement du téléphone** : courte animation qui montre les deux positions possibles (§5.1).
3. **Permission caméra** (avec explication).
4. **Test initial** : une série maximale, comptée par la caméra (§6.2). Possible de passer cette étape et de saisir un nombre à la main.
5. **Choix des objectifs** :
   - programme guidé : activé par défaut ; jours d'entraînement proposés (par ex. lun/mer/ven) ;
   - objectif quotidien : valeur proposée selon le test (§7.1), modifiable ;
   - heure du rappel (optionnel).
6. **Apple Santé** (optionnel).
7. Arrivée sur l'écran d'accueil.

---

## 4. Écrans

### 4.1 Accueil (onglet « Aujourd'hui »)
- **Anneau de progression** de l'objectif du jour (ex. 32 / 50).
- **Série de jours** (🔥 12 jours), avec les jokers disponibles (§7.3).
- **Carte « Séance du jour »** si c'est un jour de programme : semaine/jour, séries prévues (ex. 12-15-12-10-max), bouton **Commencer**.
- Sinon, bouton **Séance libre** (compte pour l'objectif du jour).
- Bouton secondaire **Ajouter manuellement**.
- Résumé de la semaine (7 pastilles : objectif atteint / partiel / manqué).

### 4.2 Séance (plein écran, mode caméra)
- Aperçu caméra avec **squelette superposé** (option désactivable).
- **Compteur géant** au centre, lisible à 2 m.
- Indicateur de série : « Série 2 / 5 — objectif 15 ».
- **Jauge d'amplitude** verticale (position haute / basse), qui devient verte quand la profondeur est atteinte.
- **Bandeau d'état** : « Placez-vous dans le cadre », « Prêt », « En cours », « Repos 0:45 ».
- Dernière correction affichée en bas (ex. « Descendez plus bas »).
- Boutons (rarement utiles en pratique) : pause, terminer la série, quitter.
- L'écran reste allumé pendant toute la séance (`isIdleTimerDisabled`).

### 4.3 Repos (même écran)
- Grand minuteur, prochaine série annoncée.
- Bouton « Passer le repos ».
- La série suivante démarre automatiquement dès que l'utilisateur reprend la position haute (après un bip de 3 s).

### 4.4 Fin de séance
- Total, nombre de pompes valides / rejetées, détail par série.
- **Score de forme** (0–100) et principaux défauts relevés.
- Durée, records battus (badge).
- Ressenti (facile / correct / difficile), qui sert à ajuster le programme (§6.4).
- Bouton « Terminer » qui enregistre dans SwiftData et dans Apple Santé.

### 4.5 Progression (onglet « Progrès »)
- Graphique (Swift Charts) : total par jour / semaine / mois.
- Graphique du **max d'affilée** dans le temps.
- Graphique du score de forme moyen.
- **Calendrier** de type heatmap (intensité = volume du jour).
- Records : max d'affilée, plus gros jour, plus longue série de jours, total cumulé.
- Liste de l'historique des séances (détail au toucher, suppression par balayage).

### 4.6 Programme (onglet « Programme »)
- Niveau actuel, semaine X / Y, prochaine séance.
- Vue de toutes les semaines (passées en gris, actuelle mise en avant).
- Bouton « Refaire un test » (recalibre le programme).
- Bouton « Changer les jours d'entraînement ».

### 4.7 Réglages
- Objectif quotidien.
- Jours d'entraînement du programme.
- Rappels : heure, relance en soirée si l'objectif n'est pas atteint.
- Coach vocal : activé / désactivé, volume relatif, voix, niveau de détail (compte seul / compte + corrections).
- Sons : activés / désactivés.
- **Sévérité de la validation** : souple / standard / stricte (§5.5).
- Affichage du squelette : activé / désactivé.
- Durée des repos (auto selon le programme, ou forcée).
- Apple Santé : activé / désactivé.
- Données : **exporter** (JSON), **importer**, tout effacer.
- À propos, confidentialité.

---

## 5. Détection des pompes par caméra (cœur de l'app)

> **Décision (décembre 2026)** : après le premier essai sur iPhone, le contrôle de la technique (§5.3 à §5.6) est jugé
> trop contraignant. L'app compte désormais **uniquement le nombre de pompes** : une descente puis une remontée de la
> tête et des épaules, d'amplitude suffisante (seuil adaptatif), sans position imposée, de profil ou de face.
> Les sections ci-dessous restent comme référence pour un éventuel mode « strict » optionnel.

### 5.1 Placement supporté
L'app gère **deux positions** et **détecte automatiquement** laquelle est utilisée.

| Mode | Placement | Points forts | Limites |
|---|---|---|---|
| **Profil** (recommandé) | Téléphone posé debout (contre un mur ou un objet), en mode paysage ou portrait, à **1,5–2,5 m** sur le côté, caméra à hauteur du sol | Angle du coude et alignement du corps mesurés de façon fiable | L'utilisateur ne voit pas bien l'écran → la voix est indispensable |
| **Face** | Téléphone posé au sol devant les mains, à **0,8–1,5 m**, incliné vers l'utilisateur | L'utilisateur voit l'écran | Profondeur estimée de façon indirecte, alignement des hanches moins fiable |

- Caméra **frontale** par défaut (l'écran est visible), avec bascule possible vers la caméra arrière (meilleure qualité).
- Orientation portrait et paysage supportées.

**Détection du mode** : en position de planche, si les deux épaules sont visibles et à peu près à la même hauteur dans l'image, avec un écart horizontal d'au moins 0,6 fois la longueur du buste → mode **Face**. Si un seul côté du corps est dominant et que la ligne épaule–hanche–cheville est à peu près horizontale → mode **Profil**. Le mode est figé pour toute la série.

### 5.2 Points du corps utilisés
Issus de `DetectHumanBodyPoseRequest` : nez, épaules, coudes, poignets, hanches, genoux, chevilles (gauche/droite).
- Chaque point a un indice de confiance ; un point dont la confiance est **< 0,3** est ignoré.
- En profil, on utilise **le côté le plus visible** (somme des confiances la plus élevée), recalculée toutes les ~0,5 s pour éviter les sauts.
- Les positions sont **lissées** (filtre One-Euro ou moyenne mobile exponentielle) pour limiter le tremblement sans ajouter de latence perceptible (< 100 ms).

### 5.3 Prérequis de démarrage (« Prêt »)
La série ne commence que lorsque, pendant **1 s** de suite :
- la personne est entièrement dans le cadre (épaules, poignets, hanches et au moins un genou ou une cheville visibles) ;
- elle est en **position de planche, bras tendus** (§5.4) ;
- **une seule personne** est détectée (sinon : « Une seule personne dans le champ »).

Puis : bip + « C'est parti ».

### 5.4 Mesures

**Mode Profil**
- **Angle du coude** θ = angle (épaule, coude, poignet).
- **Alignement du corps** α = angle (épaule, hanche, cheville), ou (épaule, hanche, genou) si la cheville n'est pas visible.
- **Hauteur relative de l'épaule** h = distance verticale épaule–poignet, normalisée par la longueur du bras mesurée en position haute.

**Mode Face**
- **Profondeur** : distance verticale (épaules – poignets) normalisée par la largeur d'épaules (qui reste stable) ; complétée par l'augmentation apparente de la taille de la tête et de la largeur d'épaules quand le buste se rapproche de la caméra.
- **Angle du coude** : calculé quand les coudes sont visibles, avec une confiance réduite.
- **Alignement** : estimation approximative (position verticale des hanches par rapport aux épaules) ; ne déclenche que des avertissements, jamais de rejet.

**Calibration implicite** : les 2 premières secondes en position haute servent de référence (longueur de bras, largeur d'épaules, hauteur d'épaules). Aucune étape de calibration manuelle n'est demandée.

### 5.5 Machine à états d'une répétition

```
        ┌──────────── θ ≥ HAUT ─────────────┐
        ▼                                   │
     [HAUT] ── θ < HAUT − 15° ──► [DESCENTE] ── θ ≤ BAS ──► [BAS]
        ▲                             │                       │
        │                    remonte sans atteindre BAS       │ θ ≥ HAUT
        │                             ▼                       ▼
        └──────────────── rep REJETÉE (« plus bas »)    rep VALIDÉE (+1)
```

Seuils selon la sévérité choisie :

| Sévérité | HAUT (bras tendus) | BAS (profondeur) | Alignement α toléré |
|---|---|---|---|
| Souple | ≥ 145° | ≤ 105° | 180° ± 30° |
| Standard (défaut) | ≥ 155° | ≤ 95° | 180° ± 20° |
| Stricte | ≥ 160° | ≤ 85° | 180° ± 12° |

(En mode Face, on raisonne sur la profondeur normalisée h avec des seuils équivalents, à étalonner lors des tests.)

**Hystérésis** de 10–15° entre les seuils pour éviter le double comptage. **Durée minimale** d'une répétition : 0,6 s (en dessous, c'est sans doute du bruit). Si la personne reste **plus de 8 s** dans une même phase, la série est mise en pause.

### 5.6 Validation de la forme et retours

Une répétition est **validée** si, sur toute sa durée :
1. la profondeur BAS est atteinte ;
2. le retour en position HAUT (bras tendus) est atteint ;
3. l'alignement α reste dans la tolérance pendant au moins 80 % des images.

Défauts détectés et retours associés :

| Défaut | Détection | Effet | Retour vocal |
|---|---|---|---|
| Amplitude insuffisante | BAS non atteint | Rejet | « Plus bas » |
| Bras non tendus en haut | HAUT non atteint avant la redescente | Rejet | « Tendez les bras » |
| Hanches qui s'affaissent | α < 180° − tolérance (hanche sous la ligne) | Rejet si persistant, sinon avertissement | « Gainez, remontez les hanches » |
| Fesses trop hautes | α > 180° + tolérance (hanche au-dessus) | Rejet si persistant, sinon avertissement | « Baissez les hanches » |
| Genoux au sol | Genou au niveau du sol et cheville hors de la ligne | Rejet | « Genoux décollés » |
| Rythme trop rapide | Répétition < 0,8 s | Avertissement | « Contrôlez la descente » |

- Les retours vocaux sont **limités** : au maximum un toutes les 4 s, et le même retour n'est pas répété plus de 2 fois de suite.
- **Score de forme** d'une répétition (0–100) : 40 pts amplitude + 20 pts verrouillage + 30 pts alignement + 10 pts tempo. Le score de la série est la moyenne des répétitions validées.

### 5.7 Performance et robustesse
- Traitement à **≥ 15 images/s** (cible 30) sur un iPhone XS / 11 ou plus récent ; analyse faite sur une file en arrière-plan, images ignorées si le traitement prend du retard.
- Résolution de capture réduite (ex. 640×480 ou 1280×720) pour économiser la batterie et éviter la surchauffe.
- **Option 3D** (`DetectHumanBodyPose3DRequest`, disponible sur les appareils avec LiDAR) : améliore le mode Face ; activée automatiquement si elle est disponible et si les tests montrent un gain.
- Perte de la personne pendant plus de 2 s → pause automatique + « Je ne vous vois plus ».
- Faible luminosité (confiance moyenne < 0,4 pendant 3 s) → message « Ajoutez de la lumière ».
- **Objectif de précision** : ≥ 95 % de comptage correct en mode Profil et ≥ 90 % en mode Face sur un jeu de vidéos de test (§10).

### 5.8 Mode de secours
Si la caméra est refusée ou indisponible, ou si l'utilisateur le choisit : **saisie manuelle** (le nombre est saisi à la fin de chaque série). Ces séances sont marquées « manuelles » (pas de score de forme) mais comptent pour l'objectif et la série de jours.

---

## 6. Programme guidé « Objectif 100 »

### 6.1 Structure
- **3 séances par semaine** (jours au choix, avec au moins 1 jour de repos entre deux séances recommandé).
- Chaque séance : **5 séries**, la dernière étant une série **« max »** (au moins X répétitions, puis autant que possible).
- Repos entre les séries : 60 s (niveaux bas) à 120 s (niveaux hauts), ajustable.
- Le programme comprend **des niveaux** plutôt qu'un calendrier fixe : on passe au niveau suivant en réussissant ses séances.

### 6.2 Test initial et tests de contrôle
- Test = une seule série maximale en forme standard (seules les répétitions validées comptent).
- Placement selon le résultat :

| Max au test | Niveau de départ |
|---|---|
| 0–5 | 1 |
| 6–10 | 2 |
| 11–20 | 3 |
| 21–25 | 4 |
| 26–30 | 5 |
| 31–40 | 6 |
| 41–50 | 7 |
| 51–60 | 8 |
| 61–75 | 9 |
| 76+ | 10 |

- **Test de contrôle** toutes les 2 semaines de programme (une séance remplacée par un test), qui peut faire monter ou descendre d'un niveau.

### 6.3 Contenu des niveaux
Chaque niveau comprend 3 séances (J1, J2, J3), de volume croissant. Exemple de base (à affiner) :

| Niveau | J1 | J2 | J3 | Repos |
|---|---|---|---|---|
| 1 | 2-3-2-2-max(≥3) | 3-4-2-3-max(≥4) | 4-5-4-4-max(≥5) | 60 s |
| 2 | 5-6-4-4-max(≥6) | 6-7-6-6-max(≥7) | 7-8-7-7-max(≥8) | 60 s |
| 3 | 9-11-8-8-max(≥10) | 10-12-9-9-max(≥12) | 12-13-10-10-max(≥14) | 60 s |
| 4 | 14-16-12-12-max(≥16) | 16-18-14-14-max(≥18) | 18-20-16-16-max(≥20) | 75 s |
| 5 | 20-22-18-18-max(≥22) | 22-25-20-20-max(≥25) | 25-28-22-22-max(≥28) | 75 s |
| 6 | 28-30-25-25-max(≥30) | 30-34-28-28-max(≥34) | 34-38-30-30-max(≥38) | 90 s |
| 7 | 36-40-34-34-max(≥40) | 40-45-36-36-max(≥45) | 45-50-40-40-max(≥50) | 90 s |
| 8 | 48-52-44-44-max(≥55) | 52-58-48-48-max(≥60) | 56-62-52-52-max(≥65) | 105 s |
| 9 | 60-66-55-55-max(≥70) | 65-72-60-60-max(≥78) | 70-78-65-65-max(≥85) | 120 s |
| 10 | 75-80-70-70-max(≥90) | 80-85-75-75-max(≥95) | **Test final : 100 d'affilée** | 120 s |

Le contenu exact est stocké dans un fichier de données (JSON embarqué) pour pouvoir être ajusté sans modifier le code.

### 6.4 Adaptation
Après chaque séance :
- **Réussie** (toutes les séries atteintes) + ressenti « facile » + max ≥ 120 % du minimum → la séance suivante passe directement au jour suivant ou au niveau suivant.
- **Réussie** → progression normale.
- **Échouée** (une série manquée de plus de 20 %) → la séance est **à refaire**.
- **2 échecs de suite** sur la même séance → retour au jour précédent (ou au niveau précédent si l'on était sur J1).
- **Plus de 7 jours sans séance** → une séance de reprise propose le niveau en cours ; au-delà de 14 jours, un test de contrôle est suggéré.

### 6.5 Fin du programme
100 pompes validées d'affilée → écran de célébration, badge, puis proposition :
- programme **d'entretien** (2 séances par semaine), ou
- **remise à zéro** avec un objectif personnalisé (ex. 150).

---

## 7. Habitude quotidienne

### 7.1 Objectif du jour
- Nombre total de pompes par jour, **toutes séances confondues** (programme, libre, manuelle).
- Valeur proposée après le test : environ 2 fois le max, arrondie à 5 (minimum 10, maximum 300). Modifiable à tout moment (prise en compte à partir du jour suivant).
- Le « jour » s'arrête à **minuit, heure locale** (option : le décaler jusqu'à 3 h du matin pour les couche-tard).

### 7.2 Série de jours consécutifs
- +1 chaque jour où l'objectif est atteint.
- Les jours de repos du programme comptent si l'objectif du jour est atteint en séance libre, sinon ils **ne cassent pas** la série si l'option « les jours de repos protègent la série » est activée (désactivée par défaut).

### 7.3 Jokers
- 1 joker gagné tous les 7 jours de série, **2 au maximum** en réserve.
- Un joker est utilisé automatiquement pour un jour manqué, ce qui préserve la série.

### 7.4 Notifications (locales)
- **Rappel quotidien** à l'heure choisie, si l'objectif n'est pas encore atteint : « Il vous reste 30 pompes pour aujourd'hui 💪 ».
- **Relance du soir** (optionnelle, par ex. 21 h) si la série est menacée.
- **Jour de programme** : « Séance du jour : niveau 4, J2 ».
- Pas de notification si l'objectif est déjà atteint. Maximum 2 notifications par jour.

### 7.5 Badges (simples, locaux)
Premières pompes, 7 / 30 / 100 / 365 jours de série, 1 000 / 10 000 pompes cumulées, max de 25 / 50 / 100 d'affilée, séance parfaite (score de forme ≥ 95).

---

## 8. Coach audio

- **Compte** : annonce de chaque répétition validée (« un, deux, trois… ») ; option pour n'annoncer que tous les 5.
- **Sons** : bip court par répétition validée, son « grave » pour une répétition rejetée.
- **Corrections** de forme (§5.6).
- **Repères** : « Plus que 3 » quand l'objectif de la série approche, « Objectif atteint, continuez si vous pouvez » pendant la série max.
- **Repos** : « Repos, 60 secondes », puis « 10 secondes », puis décompte 3-2-1.
- **Fin** : « Séance terminée : 58 pompes, score de forme 87 ».
- Session audio en mode `.playback` avec atténuation (*ducking*) de la musique de l'utilisateur, pour qu'il puisse écouter sa propre musique.

---

## 9. Données

### 9.1 Modèle (SwiftData)

```
UserProfile
  createdAt, dailyGoal, dayCutoffHour, trainingWeekdays[Int],
  reminderTime?, eveningNudge(Bool), voiceEnabled, voiceDetail,
  soundsEnabled, strictness(enum), showSkeleton, healthKitEnabled

Program
  startedAt, currentLevel, currentDay(1–3), status(active/completed/paused),
  failedAttemptsOnCurrentDay, lastTestAt

Workout
  id, startedAt, endedAt, type(program/free/test/manual),
  programLevel?, programDay?, cameraMode(profile/front/manual),
  perceivedEffort?(easy/ok/hard), formScore?, totalValid, totalRejected,
  healthKitUUID?
  └─ sets: [WorkoutSet]

WorkoutSet
  index, targetReps?, isMax, validReps, rejectedReps,
  durationSec, restAfterSec, formScore?
  └─ reps: [Rep]   (optionnel, conservé pour les statistiques de forme)

Rep
  index, timestamp, durationSec, valid, minElbowAngle, minBodyAlignment,
  maxBodyAlignment, formScore, faults[FaultType]

DailyStat (dérivée / mise en cache)
  date, total, goal, goalMet, freezeUsed

Achievement
  key, unlockedAt
```

### 9.2 Apple Santé
- À la fin de chaque séance (sauf test annulé) : écriture d'un `HKWorkout` de type `.functionalStrengthTraining`, avec début/fin et énergie active estimée (environ 0,4 kcal par pompe, approximation affichée comme telle).
- Métadonnée : nombre de répétitions (clé personnalisée), et `HKQuantityType.workoutEffortScore` à partir du ressenti si disponible.
- Écriture uniquement ; aucune lecture n'est nécessaire.

### 9.3 Widgets (via App Group)
- **Petit** (accueil) : anneau de l'objectif du jour + série de jours.
- **Moyen** : anneau + les 7 derniers jours + prochaine séance du programme.
- **Écran verrouillé** : circulaire (anneau) et rectangulaire (« 32/50 · 🔥12 »).
- Rafraîchissement : à la fin de chaque séance (`WidgetCenter.reloadAllTimelines`) et à minuit.
- Toucher le widget ouvre l'app sur l'accueil ; un *deep link* « Commencer » lance directement la séance du jour.

### 9.4 Export / import
- Export JSON complet (profil, programme, séances, séries, répétitions) via la feuille de partage.
- L'import remplace les données existantes après confirmation, avec vérification de version du format.

### 9.5 Confidentialité
- Aucune image, aucune vidéo n'est stockée ; seules les mesures dérivées (angles, scores) sont enregistrées.
- Aucune analytique, aucun traceur. Étiquette de confidentialité App Store : « Aucune donnée collectée ».

---

## 10. Qualité et tests

### 10.1 Jeu de vidéos de référence
Constituer **au moins 40 vidéos annotées** (nombre réel de pompes valides) qui varient :
- placement (profil gauche / droite, face), orientation, distance ;
- morphologie, tenue (vêtements amples / près du corps), lumière (jour, soir, contre-jour) ;
- erreurs volontaires (amplitude partielle, hanches basses, fesses hautes, genoux au sol).

Ces vidéos sont lues par un **banc de test** qui injecte les images dans le pipeline de détection et compare les résultats aux annotations (test automatisé, exécuté à chaque modification de l'algorithme).

### 10.2 Tests unitaires
- Machine à états (séquences d'angles synthétiques → comptes attendus).
- Calcul des angles et du score de forme.
- Logique du programme (progression, échecs, retours en arrière, reprise après inactivité).
- Série de jours, jokers, changement de jour (fuseaux, heure d'été, décalage de minuit).

### 10.3 Tests manuels
- Tests sur appareil : iPhone ancien supporté le plus lent, iPhone récent, avec et sans LiDAR.
- Séance de 20 min : température, batterie (cible : < 8 % de batterie pour 20 min).
- VoiceOver et Dynamic Type sur tous les écrans hors caméra.

### 10.4 Critères d'acceptation v1
- [ ] Comptage ≥ 95 % (profil) / ≥ 90 % (face) sur le jeu de référence.
- [ ] Aucun faux positif quand la personne bouge sans faire de pompes (s'assoit, se relève, s'approche du téléphone).
- [ ] Une séance complète du programme peut se faire **sans toucher l'écran** après « Commencer ».
- [ ] L'app fonctionne entièrement en mode Avion.
- [ ] Widgets, notifications et Apple Santé reflètent la séance dans les 5 s qui suivent sa fin.

---

## 11. Accessibilité et design

- Support du mode sombre (par défaut en séance), Dynamic Type, VoiceOver.
- Compteur de séance : chiffres très grands, fort contraste, lisibles à 2,5 m.
- Couleurs : vert = validé, orange = avertissement, rouge = rejeté, toujours accompagnées d'une icône ou d'un texte (jamais la couleur seule).
- Retour haptique sur les actions de l'interface (pas pendant la séance, le téléphone étant posé).

---

## 12. Feuille de route proposée

| Étape | Contenu | Durée indicative |
|---|---|---|
| **0. Prototype vision** | Capture caméra + Vision + machine à états en mode Profil, compteur à l'écran ; banc de test vidéo | 2 sem. |
| **1. MVP** | Séance libre, validation de forme + voix, historique, objectif du jour, série de jours | 3 sem. |
| **2. Programme** | Test initial, niveaux, adaptation, repos guidés, écran Programme | 2 sem. |
| **3. Intégrations iOS** | Widgets, notifications, Apple Santé, App Intents | 1,5 sem. |
| **4. Mode Face + finitions** | Mode Face, 3D LiDAR optionnel, badges, export/import, accessibilité | 2 sem. |
| **5. Bêta TestFlight** | Collecte de vidéos supplémentaires, ajustement des seuils | 2 sem. |

---

## 13. Questions ouvertes

1. **Nom définitif** et icône de l'app.
2. Faut-il conserver le détail **répétition par répétition** indéfiniment, ou le purger après 90 jours (taille de la base) ?
3. Les **seuils du mode Face** sont à déterminer de façon empirique pendant l'étape 0 : faut-il accepter de livrer ce mode en « bêta » s'il n'atteint pas 90 % ?
4. Distribution : **App Store** (gratuit) ou TestFlight / installation personnelle uniquement ?
5. Faut-il pouvoir **filmer une série** (localement, à la demande) pour se revoir ? Exclu pour l'instant pour rester sur le principe « aucune image stockée ».
