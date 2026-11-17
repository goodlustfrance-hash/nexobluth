# NexoBluth sur iPhone — préparation depuis Windows

## Ce qui est disponible

Le projet Flutter 2.2 partage les contacts, textes, fichiers, vocaux et le protocole talkie avec Android. La cible minimale est **iOS 15.0**, sur iPhone ARM64 ; ce n’est pas une promesse de compatibilité avec tous les iPhone ni une validation matérielle. Le Bluetooth et les microphones devront être testés sur de vrais appareils. Aucun iPhone ni Mac local n’est disponible dans cette session.

L’utilisateur a confirmé le 17 novembre 2026 la mise à jour des deux Android, la conservation de ses messages Samsung et le fonctionnement du Honor. Il possède un abonnement Apple Developer Program actif. Les performances audio de chaque modèle n’ont pas été mesurées ici.

Lors de la préparation TestFlight, il a confirmé être le seul testeur et ne toujours pas disposer d’iPhone. Les coordonnées, descriptions et consignes bilingues sont enregistrées chez Apple, et un groupe interne personnel est créé. Le build attend encore la déclaration de chiffrement ; une demande de clarification a été envoyée à Apple avec son accord. Cette préparation ne rend pas la version iOS installable sur Samsung ou Honor et ne constitue pas un essai sur iPhone réel.

L’APK Android ne s’installe pas sur iPhone. La fabrication iOS utilise Xcode sur macOS. Depuis Windows, un exécuteur macOS hébergé permet de compiler ; l’installation sur un téléphone nécessite ensuite la signature Apple et une méthode de distribution autorisée. La compilation, l’activation des comptes et le téléchargement TestFlight demandent Internet ; **les conversations de NexoBluth fonctionnent ensuite sans Internet, à portée BLE**.

## Première étape : compilation sans certificat

**Réalisée le 17 novembre 2026 :** [contrôle nº 4 réussi](https://github.com/goodlustfrance-hash/nexobluth/actions/runs/43996364636), compilation iPhone release et test natif Opus/PCM sur simulateur iPhone 17 Pro. Résultats et empreinte du bundle non signé dans [VALIDATION.md](VALIDATION.md). Cette première étape est désormais complétée par une IPA signée ci-dessous.

Le workflow `.github/workflows/ios-check.yml` est uniquement déclenché manuellement depuis **GitHub → dépôt privé NexoBluth → Actions → NexoBluth iOS - compilation et test natif → Run workflow**. Il ne demande aucun secret Apple et n’envoie rien à App Store Connect.

Il installe Flutter 3.50.0 au commit exact, résout `pubspec.lock`, lance l’analyse et les tests, compile la version release ARM64 sans signature et vérifie les permissions et symboles du codec. Il démarre ensuite un simulateur iPhone et exécute `integration_test/ios_smoke_test.dart` : chargement du codec Opus et du composant PCM réels, encodage/décodage d’une trame. Ce test n’ouvre pas le micro, n’émet pas de son et ne prétend pas tester Bluetooth.

L’artefact `NexoBluth-iOS-UNSIGNED-…` n’est conservé que si tous les contrôles passent. **Ce bundle technique n’est pas installable directement sur un iPhone**. Le workflow a une limite de 40 minutes et conserve ses fichiers sept jours. Les quotas et éventuels coûts GitHub Actions dépendent du compte ; aucun budget ni abonnement n’est modifié par le projet.

Le dépôt doit contenir les sources extraites à sa racine, y compris `.github`, `ios`, `lib`, `integration_test`, `pubspec.yaml` et `pubspec.lock`. Ne pas déposer seulement l’archive ZIP, ni les dossiers `.tooling`, `build`, les clés ou les APK.

## Distribution avec le compte Apple actif

**IPA signée 2.2.0 (8) envoyée à TestFlight :** [compilation réussie](https://github.com/goodlustfrance-hash/nexobluth/actions/runs/44003453281). La fiche Apple et le transfert depuis Windows sont réalisés ; voir [TESTFLIGHT_WINDOWS.md](TESTFLIGHT_WINDOWS.md) pour l’état et les étapes restantes. Le Bundle ID, le certificat et le profil sont configurés ; les trois secrets de signature GitHub ont été enregistrés avec l'accord du propriétaire. Les contrôles sont décrits dans [SIGNATURE_IPHONE.md](SIGNATURE_IPHONE.md). Cette IPA ne s'installe pas en ouvrant simplement le fichier sur un iPhone.

1. La fiche iOS **NexoBluth** est créée : App Store ID `6835697762`, identifiant `com.nexobluth.nexobluth`, équipe `7G674CY6CW`.
2. Configurer la signature de distribution dans le service de compilation : équipe Apple, identifiant, certificat et profil correspondant, ou intégration App Store Connect permettant leur gestion. Les clés `.p8`, certificats `.p12` et mots de passe doivent être saisis dans son stockage de secrets, jamais dans le dépôt ni dans une conversation.
3. Pour reproduire la construction signée depuis Windows, lancer le workflow manuel `ios-sign.yml`. L'IPA 2.2.0 (8) est déjà fabriquée et contrôlée ; les fichiers et empreintes sont dans `artifacts`. Sur un Mac déjà configuré pour l'équipe, `bash tool/build_ios.sh archive` permet aussi de préparer une archive. Aucun de ces parcours n'envoie automatiquement la version chez Apple.
4. La version signée est chargée dans App Store Connect. Terminer les informations de test et les questions de chiffrement selon [TESTFLIGHT_WINDOWS.md](TESTFLIGHT_WINDOWS.md). **Ne pas déclarer automatiquement le chiffrement exempt** : NexoBluth utilise des bibliothèques cryptographiques et un protocole applicatif propres à ce projet.
5. Inviter un testeur possédant un iPhone. Les tests externes peuvent nécessiter une revue Apple. Le testeur installe TestFlight puis NexoBluth depuis l’invitation ; aucune APK, aucun câble vers votre PC Windows n’est nécessaire pour cette installation.
6. Une version TestFlight expire au bout de 90 jours. La publication durable passe par la validation App Store et l’entretien de l’application. Aucune invitation ni publication n’est envoyée automatiquement par les scripts fournis.

Conserver durablement la même équipe, le même Bundle ID et les droits Keychain pour préserver l’identité iOS lors des mises à jour. Installer NexoBluth sur un nouvel iPhone crée une nouvelle identité locale ; ce projet ne migre pas automatiquement les messages présents sur les Android.

## Essai iPhone ↔ Samsung et iPhone ↔ Honor

1. Installer la même génération 2.2 sur tous les appareils. Sur l’iPhone, autoriser Bluetooth. Autoriser la caméra seulement pour scanner les cartes, et le microphone quand la fonction vocale le demande.
2. Ajouter les contacts dans les deux sens : l’iPhone scanne la carte du Samsung puis le Samsung celle de l’iPhone ; répéter avec le Honor. Comparer les empreintes.
3. Placer les téléphones à un mètre. Activer le mode avion, couper Wi-Fi et données mobiles, puis réactiver Bluetooth dans Réglages. Garder les applications ouvertes et les écrans déverrouillés. Démarrer le réseau et attendre le voisin connecté.
4. Envoyer un texte dans chaque sens, puis vérifier le reçu final. Le statut de copie chez un voisin ne suffit pas.
5. Envoyer une petite photo locale et un PDF, accepter leur réception et ouvrir le résultat. Sur iOS, utiliser des fichiers déjà téléchargés dans Fichiers, sans dépendre d’iCloud pendant l’essai.
6. Enregistrer un vocal de trois secondes, le recevoir et l’écouter. Répondre depuis l’autre plateforme. Vérifier le haut-parleur et le volume multimédia.
7. Inviter au talkie, accepter puis maintenir pour parler. Relâcher pour couper le micro et laisser répondre. Tester les deux sens, le refus, le passage à l’arrière-plan et une coupure Bluetooth. Voir [VOIX.md](VOIX.md).

Les vocaux et fichiers attendent une liaison directe, sans relais ni LoRa. Le direct dure au plus 30 secondes par prise et 15 minutes par session. Les transferts de fichiers se mettent en pause pendant le direct. L’iPhone endormi n’est pas un relais permanent : cette version arrête volontairement le réseau et le direct en arrière-plan.

## Configuration native livrée

- `Info.plist` : Bluetooth, caméra et microphone, descriptions françaises ; pas de mode audio en arrière-plan ni d’exception réseau HTTP générale.
- `Runner.entitlements` : groupe Keychain lié au Bundle ID ; le coffre est exclu des sauvegardes par `AppDelegate.swift`.
- `ios/Podfile` et `pubspec.yaml` : intégration CocoaPods des plugins natifs. Le contrôle Xcode du 17 novembre a révélé un chemin de binaire invalide dans le paquet Swift de `opus_codec_ios` 3.0.5 ; Swift Package Manager est donc désactivé pour ce projet, selon le mécanisme de compatibilité Flutter. Réévaluer ce réglage lors de la mise à niveau du plugin et du SDK ; les hooks natifs de `path_provider_foundation` restent gérés par Dart.
- `Flutter/Debug.xcconfig` et `Release.xcconfig` : inclusion des réglages Pods et ancrage du symbole Opus utilisé à travers FFI pour conserver la dépendance dynamique. Le workflow vérifie sa présence effective dans le bundle.
- `tool/build_ios.sh`, `tool/verify_ios_bundle.py`, `integration_test/ios_smoke_test.dart` : fabrication et contrôles natifs. Un fichier source configuré et une analyse Dart réussie ne constituent pas une compilation Xcode réussie.

## Références

- [Flutter : fabriquer et distribuer une application iOS](https://docs.flutter.dev/deployment/ios).
- [Flutter : plateformes prises en charge](https://docs.flutter.dev/reference/supported-platforms).
- [Apple : TestFlight et expiration des versions](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/).
- [GitHub : machines hébergées pour Actions](https://docs.github.com/en/actions/reference/runners/github-hosted-runners).
- [GitHub : signature Apple et secrets de compilation](https://docs.github.com/en/actions/how-tos/deploy/deploy-to-third-party-platforms/sign-xcode-applications).
