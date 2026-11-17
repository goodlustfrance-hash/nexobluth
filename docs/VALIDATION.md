# Validation de NexoBluth 2.2 — 16 et 17 novembre 2026

## IPA iPhone signée — 17 novembre 2026

[Compilation signée nº 4 réussie](https://github.com/goodlustfrance-hash/nexobluth/actions/runs/44003453281), commit `141dd6d90c6691a73d84f97aff498fce9626e046`, durée totale 2 min 47 s. Version **2.2.0 (8)**, minimum iOS 15.0, équipe `7G674CY6CW`, Bundle ID `com.nexobluth.nexobluth`.

- Analyse : aucun problème ; 67 tests Flutter réussis, et contrôles Python du profil réussis (profil valide et neuf cas refusés).
- Import du certificat Apple Distribution et de sa clé privée : réussi. Profil `NexoBluth App Store`, UUID `4955bb8c-5d3f-46da-80fc-e84053d5b149` ; certificat SHA-1 `1D403569E907EA28A095A3565498E4D9FC3BEBCF`.
- Compilation de l'archive, export IPA App Store, `codesign --verify --deep --strict`, vérification du certificat feuille, du profil embarqué, des droits Keychain/TestFlight, des permissions et des symboles/liaisons Opus : tous réussis.
- Nettoyage du trousseau et des profils temporaires sur le Mac : réussi. Les trois secrets GitHub restent disponibles pour les compilations manuelles ultérieures, conformément à l'autorisation du propriétaire.
- Artefact GitHub nº `14293900899`, `NexoBluth-iOS-SIGNED-4`, **65 197 246 octets**, SHA-256 `d0206eef5b90ceb866807609518422a2802cb6892372b8e3cdf14310701d26f1`, téléchargé et comparé à l'empreinte GitHub. Il contient l'IPA, les dSYM et le rapport de validation.
- IPA extraite : `artifacts/NexoBluth-2.2.0-build8-AppStore.ipa`, **24 719 502 octets**, SHA-256 `4c21b88990d3a66313f9042f1a6f34bc8bfad250f0545bafb9f02f87dd409212`. Intégrité ZIP, empreinte et métadonnées du bundle revérifiées sous Windows. Rapport : `artifacts/NexoBluth-iOS-build8-validation.json`.

**L'IPA a été envoyée et traitée par Apple le 17 novembre 2026.** Fiche NexoBluth nº `6835697762`, transfert Windows via l'API officielle et une clé dédiée autorisée par le propriétaire. Les cinq parties ont été reçues, l'upload est `COMPLETE` et le build `VALID`, sans erreur ni avertissement à 02:54 UTC. Identifiant Apple : `141decb2-20c5-41ce-b87a-b29121438b6d`. Les quatre tests négatifs du script Windows refusent une IPA modifiée, un autre Bundle ID, un rapport sans signature validée et une autre équipe avant lecture de clé ou réseau. Voir [TESTFLIGHT_WINDOWS.md](TESTFLIGHT_WINDOWS.md) pour les étapes de distribution restantes. Les essais Bluetooth/microphone/haut-parleur sur un vrai iPhone avec Samsung/Honor restent à réaliser. L'IPA de distribution App Store ne s'installe pas directement par ouverture du fichier.

## Préparation iOS — 17 novembre 2026

L’utilisateur confirme la mise à jour Samsung avec conservation des messages et le fonctionnement du Honor après mise à jour. Il souhaite une distribution iPhone, sans disposer lui-même d’un Mac ni d’un iPhone, et indique un abonnement Apple Developer actif. Cette déclaration ne remplace pas les mesures audio/radio.

Ajouts de cette première étape : Podfile iOS 15, inclusions Pods et ancrage de liaison Opus dans les configurations Xcode ; workflow macOS manuel, vérification du bundle et test d’intégration iOS du codec/PCM. `flutter analyze --no-pub` : aucun problème. Les résultats natifs de ce premier contrôle sont consignés ci-dessous ; la signature réalisée ensuite est décrite en tête de document.

Après ajout de la dépendance `integration_test` du SDK : **67 tests locaux réussis**. Syntaxes Python, Bash (script et blocs du workflow), YAML et plist vérifiées. Archive dédiée `artifacts/NexoBluth-v2.2-iOS-source.zip` ; l’APK Android déjà installée reste conservée.

### Compilation et test natif iOS réussis

[Contrôle GitHub Actions nº 4](https://github.com/goodlustfrance-hash/nexobluth/actions/runs/43996364636), terminé avec succès le 17 novembre 2026, commit `c791c652b1544cbcc326e174d624bf8c367addc1`. Machine macOS 26 ARM64, Xcode 26.6 (17F113), Flutter 3.50.0 au commit vérifié `ab2912035e160d9cad6306df307576da6128ebdb`.

- Analyse Dart : aucun problème ; suite de tests : 67 succès rapportés. Le cas natif spécifique à Windows retourne sans exécution sur macOS ; la preuve du codec iOS est le test d’intégration distinct ci-dessous.
- Compilation release pour iPhone ARM64 **réussie**, `Runner.app` annoncé à 25,7 MB. Version `2.2.0` (4), Bundle ID `com.nexobluth.nexobluth`, minimum iOS `15.0`.
- Vérification sur Mac des descriptions de permissions, du bundle, des symboles Opus et de sa dépendance de chargement dynamique : **réussie**.
- `integration_test/ios_smoke_test.dart` sur simulateur **iPhone 17 Pro** : **réussi**. Chargement réel d’Opus et initialisation du composant PCM, encodage/décodage de 640 échantillons. Aucune capture micro, émission de son ni radio Bluetooth testée par ce scénario.
- Artefact récupéré : `artifacts/NexoBluth-iOS-UNSIGNED-4.zip`, **10 523 600 octets**, SHA-256 `81c041acf66674cca938babefcda35fb78539c8ffb80487205196c7dc64bc755`. Empreinte comparée à GitHub, intégrité des deux ZIP et métadonnées plist revérifiées sous Windows. Copie GitHub conservée jusqu’au 24 novembre ; copie locale conservée dans le projet.
- Le paquet Swift d’`opus_codec_ios` 3.0.5 présente un chemin de XCFramework invalide avec cette version de Flutter. Le projet sélectionne son intégration **CocoaPods** via `flutter.config.enable-swift-package-manager: false`. Aucun paquet du cache Pub n’a été modifié.

**Cet ancien bundle non signé n'est pas installable directement sur iPhone.** L'IPA signée ultérieure est décrite en tête de document. Le succès du simulateur ne valide pas les échanges radio, le microphone, le haut-parleur, la portée ou l’autonomie.

## Version 2.2.0+4 : vocaux et talkie-walkie

- `flutter analyze --no-pub` : **aucun problème**.
- `flutter test --no-pub --reporter expanded` : **67 tests réussis**. Les 50 tests précédents sont conservés ; ajout du transfert M4A, du chiffrement vocal, de la négociation et des tours de parole, des interruptions/annulations et de l’interface.
- Couverture voix : acceptation avant audio, deux sens, un seul microphone lors d’appuis concurrents, relâchement pendant le démarrage natif, blocage/déconnexion, invitation refusée ou annulée immédiatement, anciens contrôles/invitations, mauvaise session, réflexion, AEAD altérée, ancien tour, timeout, permission refusée, vocal trop court, annulation et interruption du système. Le codec Opus natif Windows encode/décode réellement 640 échantillons dans la borne de 100 octets.
- Interface talkie testée à **360 × 760** : invitation, acceptation, maintien et relâchement sans erreur de mise en page. Les captures réelles Flutter 390 × 844 de l’accueil, du chat et du talkie sont dans `artifacts/nexobluth-v2.2-*.png`. Chat et talkie inspectés visuellement. Les contacts et la liaison des captures sont simulés.
- Les tests réseau emploient les primitives cryptographiques réelles et la fragmentation BLE au MTU minimum sur un transport mémoire. La capture micro et la sortie audio sont remplacées dans ces tests : **cela ne valide pas leur fonctionnement ni la fluidité radio sur Samsung/Honor**.
- **Terrain : seuls les textes v2 ont été déclarés fonctionnels par l’utilisateur sur Samsung S21 et Honor Magic. Les fichiers, vocaux, le son en direct et les interruptions natives restent à essayer sur les deux appareils.** Guide : [VOIX.md](VOIX.md). iOS fourni en source ; aucune compilation Xcode ni mesure sur iPhone sur cet hôte Windows.

### APK 2.2 livrée et vérifiée

- `artifacts/NexoBluth-v2.2-android.apk` : release réussie, **73 890 456 octets** (70,47 Mio), paquet `com.nexobluth.nexobluth`, versionName `2.2.0`, versionCode `4`, minSdk 24, target/compileSdk 36 ; ARM64, ARM32 et x86_64.
- SHA-256 : `21b828d2a5318a283d2c9d446ab8c318bd045b237e54c7ae5430fbec0527b5fa` ; empreinte dans le fichier `.apk.sha256` adjacent.
- Certificat SHA-256 : `7fd5f3ec5740f2e8c7912cc297d601d6e9de9211e178ce321b7542c4ac93d97d`, comparé avec la 2.1 et identique à la v2. Signature de développement conservée pour la mise à jour ; ce n’est pas une signature de publication Play Store.
- `apksigner verify`, `zipalign -c -P 16 4` et intégrité ZIP : réussis. **21 bibliothèques natives** ; tous les segments ELF LOAD 64 bits ont un alignement d’au moins 16 Kio. `libopus.so` : 16 384 octets pour les trois architectures. Vérifications reproductibles : `tool/verify_android.ps1`, `tool/verify_native.py`.
- Permission `RECORD_AUDIO` présente. INTERNET, permissions générales de stockage/médias, MANAGE_EXTERNAL_STORAGE et REQUEST_INSTALL_PACKAGES absentes du manifeste final. Les fichiers audio utilisés par le lecteur sont locaux.
- Le plugin PCM 3.3.3 déclarait un compileSdk 33 incompatible avec AndroidX ; l’adaptation à 36 est dans le projet Gradle, sans modifier le paquet Pub. Opus 1.5.2 est compilé par son plugin avec le NDK 28.
- `artifacts/NexoBluth-v2.2-source.zip` contient les sources, tests, projets Android/iOS, guides et scripts. SDK, caches, APK et clés de signature exclus ; intégrité et empreinte contrôlées par `tool/package_source.py`.
- Installer la 2.2 **sur les deux téléphones, sans désinstaller ni effacer les données**. La mise à jour sur appareil et la nouvelle permission Microphone restent à vérifier par l’utilisateur.

## Historique 2.1

## Version 2.1.0+3 : pièces jointes

- Dépendances exactes ajoutées : `file_picker` 13.3.3 et `open_filex` 5.0.0 ; résolution réussie, verrou transitoire mis à jour. SDK Android 34 installé en plus des plateformes 35/36 à la demande des plugins.
- `flutter analyze --no-pub` : aucun problème.
- `flutter test --no-pub --reporter expanded` : **50 tests réussis**, dont les 33 tests précédents, 16 tests de pièces jointes et 1 test de leur interface.
- Pièces jointes : consentement, flux chiffré pour JPEG/PDF/MP4, bornes, fichier modifié pendant import, index et ciphertext altérés, redémarrage avec queue tronquée, refus/blocage, pause/reprise, anciens contrôles, faux reçu, réflexion, SHA-256 erroné, pertes du reçu final, coffre défaillant à l’acceptation et à la fin, coexistence avec les textes, conservation du coffre v2.
- Captures 390 × 844 : `artifacts/nexobluth-v2.1-accueil.png` et `artifacts/nexobluth-v2.1-chat.png`, produites par `tool/preview_test.dart`. Le chat et ses boutons de réception ont été inspectés visuellement. Les noms et offres des captures sont des données de démonstration, pas des transferts observés sur téléphones.
- Interface de réception/acceptation/ouverture testée à 360 × 760, sans dépassement de mise en page détecté.
- Les tests utilisent les primitives réelles, des blobs sur disque et la fragmentation BLE réelle via un transport mémoire. Ils ne constituent pas un essai GATT matériel.
- **Terrain : l’utilisateur a déclaré que les textes v2 fonctionnaient sur Samsung S21 et Honor Magic. Les fichiers v2.1, la reprise radio et le lecteur externe restent à essayer sur ces appareils.** Aucune vitesse n’est annoncée. iOS n’a pas été compilé sur cet hôte Windows.

Le protocole des fichiers, ses limites et les copies déchiffrées sont documentés dans [FICHIERS.md](FICHIERS.md). La procédure de mise à jour sans désinstallation et d’essai hors Internet est dans [INSTALLATION_ANDROID.md](INSTALLATION_ANDROID.md).

### APK 2.1 livrée et vérifiée

- `artifacts/NexoBluth-v2.1-android.apk` : compilation release réussie, **68 716 200 octets** (65,53 Mio), identifiant `com.nexobluth.nexobluth`, versionName `2.1.0`, versionCode `3`, minSdk 24, target/compileSdk 36 ; ARM64, ARM32 et x86_64.
- SHA-256 APK : `7438cb808345f97805122f256513b6c6fb581e2085e5625345273185a1b59baf` ; fichier `.apk.sha256` adjacent.
- Certificat SHA-256 : `7fd5f3ec5740f2e8c7912cc297d601d6e9de9211e178ce321b7542c4ac93d97d`, **identique à celui de l’APK v2**, comparé avec `apksigner`. Signature de développement, pas signature de publication Play Store.
- `apksigner verify`, alignement `zipalign -c -P 16 4` et intégrité ZIP : réussis. Métadonnées de paquet/version et permissions contrôlées avec `aapt` par `tool/verify_android.ps1`.
- INTERNET, permissions générales de stockage/médias, MANAGE_EXTERNAL_STORAGE et REQUEST_INSTALL_PACKAGES : absentes de l’APK. Le FileProvider est non exporté et pointe sur la ressource dédiée au seul cache `nexobluth_views/`. Sauvegardes Android désactivées.
- `artifacts/NexoBluth-v2.1-source.zip` et son `.sha256` : sources, projets Android/iOS, tests, guides et scripts ; SDK, caches, APK et clés de signature exclus.
- Mise à jour des données vérifiée au niveau du coffre par un test. L’installation en remplacement sur les deux appareils reste à exécuter par l’utilisateur ; ne pas désinstaller la v2.

## Historique de validation de la version 2.0

Les résultats et empreintes ci-dessous concernent les anciens artefacts **v2.0**, conservés pour comparaison.

Environnement : Windows, Flutter 3.50.0, Dart 3.14.0, Java 21.0.12. SDK Android 36, Build Tools 36.0.0, plateforme additionnelle 35, CMake 3.22.1 et NDK 28.2.13676358 installés pour la compilation. Dépendances exactes dans `pubspec.yaml`, transitives verrouillées dans `pubspec.lock`.

## Résultats locaux

| Contrôle | Résultat |
|---|---|
| Résolution des dépendances | Réussie |
| Formatage Dart | Appliqué |
| Analyse statique (`flutter analyze`, puis `dart analyze` après les derniers changements) | Aucun problème signalé |
| `flutter test --no-pub` | **33 tests réussis** |
| Capture Flutter de l’accueil et du chat | 2 PNG à 390 × 844, inspectés visuellement |
| Interface sur petit écran | Accueil, réseau, réglages et conversation vérifiés à 360 × 760 |
| XML Android / plist iOS | Syntaxe valide ; Keychain configuré dans les 3 configurations Xcode |
| Bundle Flutter debug, avec les hooks natifs Android | Réussi après installation du SDK |
| APK Android release | Réussie : version 2.0.0+2, 68 260 603 octets, signature de développement |
| Vérification APK | Signature v2 valide, intégrité ZIP et alignement 16 Kio vérifiés |
| Manifeste release final | Permission INTERNET absente ; allowBackup=false |
| Compilation iOS | Non exécutée : Xcode / macOS indisponibles sur cet hôte |
| Téléphones et boîtiers réels | Non disponibles ; aucune portée ou autonomie mesurée |

Scripts : `tool/check.ps1`, `tool/build_android.ps1`, `tool/package_source.py`. Les captures de `tool/preview_test.dart` emploient de vrais widgets, polices et icônes Flutter ; les contacts/messages affichés sont des données de démonstration en mémoire.

## Couverture des 33 tests

Les 14 tests historiques continuent à couvrir le chat direct v1 : invitations, fragmentation au MTU minimum, ordre et doublons, limites et expiration, AES-GCM avec clés incorrectes, altérations, rejeux, anciennes sessions, authentification mutuelle, Unicode, ACK perdu ou absent, fermeture pendant attente et ancienne interface.

Les 19 nouveaux tests portent sur :

1. Cartes publiques, empreintes et restauration stable de l’identité.
2. Déchiffrement uniquement par le destinataire, signatures altérées, nonces et IDs liés au contenu signé.
3. Expiration, dérive d’horloge, tailles et reçus invalides.
4. Coffre sur fichiers : absence de texte clair, mauvaise clé refusée, redémarrage et récupération après corruption d’un instantané.
5. A → B → C avec reçu signé final, sans texte clair affiché chez le relais ni doublon reçu.
6. Deux rencontres séparées, relais redémarré entre les deux, puis retour différé du reçu.
7. Consentement au relais et blocage d’un contact.
8. Reçu d’un mauvais expéditeur incapable de confirmer une livraison.
9. Disque du relais en erreur : aucun dépôt confirmé, même après rejeu.
10. Expiration et reprise du coffre de l’expéditeur.
11. LoRa désactivé par défaut, limite UTF-8 et trois tentatives espacées.
12. Limite de sauts au relais.
13. Nettoyage persistant des reçus associés à l’historique, en préservant les envois en attente.
14. Champs ToRadio, PRIVATE_APP 256 et absence de consentement MQTT.
15. Fixture protobuf fixe, champs inconnus et endian des fixed32.
16. Refus de configuration inconnue, MQTT activé ou canal ponté.
17. Fragments LoRa désordonnés, doublons, isolation par source, taille et expiration.
18. Nouvelle interface sur petit écran.
19. Conversation affichant l’attente sans prétendre à une livraison.

Les échanges maillés des tests passent dans un transport mémoire utilisant la fragmentation BLE réelle au payload minimum de 20 octets et un réassemblage en ordre inversé. Les enveloppes, signatures, routeur et coffre sont ceux de l’application. **Cela n’exerce pas Android Bluetooth, CoreBluetooth, Keychain/Keystore ou la radio Meshtastic.**

## Matrice de terrain à exécuter

| Scénario | Attendu | État |
|---|---|---|
| Android ↔ Android, Android ↔ iOS, iOS ↔ iOS | Découverte des deux rôles, texte et reçu | À tester |
| Trois téléphones A/B/C, A et C hors portée | B relaie sans lire ; C reçoit puis A est confirmé | À tester |
| B arrêté puis déplacé avant rencontre avec C | Reprise depuis son coffre, pas de perte ni doublon | À tester |
| Permission refusée, Bluetooth coupé, reconnexion | Message d’erreur exploitable, file conservée | À tester |
| Passage en arrière-plan / retour / arrêt forcé | Réseau suspendu, données persistantes, reprise au retour | À tester |
| Coffre natif et clé disparue | Aucune réinitialisation silencieuse du coffre existant | À tester |
| Sauvegardes OS / transfert d’appareil | Exclusions et accès Keychain/Keystore vérifiés | À tester |
| Caméra QR hors réseau dès le premier usage | Scan local et saisie alternative fonctionnels | À tester |
| Deux Meshtastic, canal privé, aucun pont Internet | Texte E2EE puis reçu final via LoRa | À tester |
| Meshtastic avec MQTT/uplink/downlink | Connexion refusée par la garde locale | À tester |
| Coupure au milieu des fragments LoRa | Pas de fausse livraison, retries bornés | À tester |
| Charge, batterie, portée et latence | Mesures sur modèles et configurations documentés | À mesurer |

## Avant diffusion publique

Une APK signée avec une clé de développement n’est pas une version Play Store. Il reste la signature de distribution, les essais natifs Android/iOS, l’audit indépendant du format cryptographique et des parseurs, puis la validation radio par combinaison matériel/firmware. Le code ne promet ni réseau mondial disponible, ni service d’urgence, ni fonctionnement permanent sous suspension iOS.

Note de maintenance : le plugin BLE Android émet un avertissement de migration future vers Built-in Kotlin. La configuration Flutter générée conserve les options de compatibilité nécessaires ; toute mise à niveau de Flutter/AGP doit être revalidée. Cet avertissement ne constitue pas un résultat de test radio.

## Artefacts livrés

- `artifacts/NexoBluth-v2-android.apk` : APK universelle `arm64-v8a`, `armeabi-v7a`, `x86_64`, minSdk 24, targetSdk 36, paquet `com.nexobluth.nexobluth`.
- SHA-256 APK : `28c3e3ad710bbac33d81af8027fc62af424ef156e9a95b3e652129cb65b1bf12`.
- `artifacts/NexoBluth-v2-source.zip` : sources, projets natifs, tests, guides et scripts ; SDK/caches/clés exclus. Son empreinte se trouve dans le fichier `.zip.sha256` adjacent.
- `artifacts/nexobluth-v2-accueil.png` et `artifacts/nexobluth-v2-chat.png` : aperçus de l’interface.

Le manifeste final contient aussi ACCESS_NETWORK_STATE, ajouté transitivement, et la permission interne AndroidX DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION. Il ne contient pas INTERNET. Aucun téléphone n’a été installé ou testé dans cette session.
