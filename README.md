# NexoBluth 2.2

**iPhone depuis Windows :** fiche Apple créée et IPA **2.2.0 (8) compilée, signée et envoyée à TestFlight**. Contrôles de signature et d’Opus réussis sur macOS hébergé ; envoi effectué directement depuis Windows. Voir [TESTFLIGHT_WINDOWS.md](docs/TESTFLIGHT_WINDOWS.md) pour l’état Apple et la procédure, puis [INSTALLATION_IPHONE.md](docs/INSTALLATION_IPHONE.md). Cible iOS 15+ ; essais sur de vrais iPhone encore nécessaires.

La 2.2 ajoute **les messages vocaux enregistrés et le talkie-walkie en direct**, chiffrés sur Bluetooth. Voir [le guide vocal](docs/VOIX.md) pour les deux parcours et leurs tests. Le direct est une fonction de développement : sa fluidité sur Samsung/Honor et iPhone reste à mesurer sur matériel.

Application Flutter de messagerie privée Android / iOS, sans Internet applicatif : **maillage Bluetooth, messages conservés entre les rencontres et extension Meshtastic / LoRa**. L’interface est en français.

Le code du moteur et de l’interface est implémenté et testé localement. L’utilisateur a confirmé les échanges de textes de la v2 entre son Samsung S21 et son Honor Magic. **Version de développement : les transferts de fichiers sur ces téléphones, iOS et Meshtastic restent à vérifier sur le matériel.** Un chemin de relais ou un déplacement physique reste indispensable ; le logiciel ne crée pas une couverture mondiale à lui seul. Aucun serveur distant, compte en ligne, SDK publicitaire ou service d’analytics applicatif n’est ajouté.

## Ce que contient cette version

- Identité durable et contacts publics par QR / code, avec vérification d’empreinte dans les deux sens.
- Scan et annonce BLE simultanés ; jusqu’à deux connexions centrales et trois connexions périphériques par téléphone, sous réserve des limites du matériel.
- Routage multi-saut applicatif, inventaires, demandes, déduplication, expirations et budgets de copies.
- Stockage chiffré des messages et des enveloppes à relayer ; reprise après fermeture et redémarrage.
- AES-256-GCM de bout en bout ; clés de contenu dérivées par X25519 + HKDF-SHA256 ; enveloppes signées Ed25519. Un relais ne possède pas la clé privée du destinataire.
- Reçus signés et chiffrés du destinataire. « Copié chez un voisin » et « Transmis au boîtier LoRa » restent distincts de « Reçu par le destinataire ».
- Relais volontaire, contacts bloqués, arrêt des tentatives locales, durées de 1 heure / 24 heures / 7 jours et nettoyage d’historique.
- Adaptateur BLE Meshtastic : PhoneAPI, lecture de configuration, port privé 256, fragmentation LoRa, refus si MQTT local ou ponts du canal activés, cadence et tentatives bornées.
- Écrans Messages, Réseau et Réglages ; gestion du cycle de vie et QR hors ligne.
- Photos, documents et vidéos chiffrés, jusqu’à **25 Mo par fichier**, directement entre deux contacts BLE. Acceptation explicite, progression, pause/reprise et reprise après coupure ou redémarrage ; ouverture et export par le sélecteur système. Voir [les fichiers et leur protocole](docs/FICHIERS.md).

Les conversations sont individuelles. Les groupes, appels simultanés dans les deux sens, cartes, notifications en arrière-plan, secours/SOS garanti, Reticulum et satellite ne sont pas implémentés. La voix et les fichiers ne sont ni relayés par le maillage ni transmis par LoRa. NexoBluth n’est pas compatible au niveau protocole avec Bitchat. La version 1 reste dans les sources comme référence historique ; `main.dart` lance exclusivement la version 2.2.

## Commencer

L’APK de mise à jour est `artifacts/NexoBluth-v2.2-android.apk`. Installer sur **les deux téléphones sans désinstaller l’ancienne version**. Voir [les tests vocaux](docs/VOIX.md), [l’installation et le test des fichiers](docs/INSTALLATION_ANDROID.md) et les résultats de compilation dans [VALIDATION](docs/VALIDATION.md). Le bundle iOS non signé est conservé dans `artifacts/NexoBluth-iOS-UNSIGNED-4.zip` ; il ne s’installe pas directement sur iPhone.

1. Lire [l’architecture et le protocole](docs/ARCHITECTURE.md), puis [la validation](docs/VALIDATION.md).
2. Installer l’app sur deux téléphones réels à l’aide des commandes ci-dessous.
3. Dans Réglages, choisir son nom. Échanger les cartes QR **dans les deux sens** et comparer les empreintes en personne ou par un moyen de confiance.
4. Sur les deux téléphones, activer le Bluetooth, laisser l’application ouverte et choisir **Démarrer le réseau**.
5. Ouvrir une conversation et écrire. En l’absence du contact, l’enveloppe attend dans le coffre local.
6. Pour un troisième téléphone relais, activer **Réglages → Aider en devenant relais**. Il n’a pas besoin d’importer les contacts pour transporter leurs enveloppes illisibles.
7. Pour LoRa, suivre [le guide Meshtastic](docs/MESHTASTIC.md). Aucun boîtier n’est nécessaire au chat BLE.

Test hors ligne : activer le mode avion puis réactiver uniquement Bluetooth. Sur certains Android anciens, le service de localisation système est aussi nécessaire au scan. Les horloges des téléphones doivent être raisonnablement synchronisées : tolérance de cinq minutes pour une date de création future.

## Versions et dépendances exactes

Flutter **3.50.0**, Dart **3.14.0** ; Android minimum **API 24**, iOS minimum **15.0**. Les versions transitives sont verrouillées dans `pubspec.lock`.

```yaml
environment:
  sdk: '>=3.14.0 <4.0.0'
  flutter: '>=3.50.0'

dependencies:
  flutter:
    sdk: flutter
  material_ui: 1.1.0
  bluetooth_low_energy: 6.2.1
  cryptography: 2.9.0
  qr_flutter: 4.1.0
  mobile_scanner: 7.5.0
  flutter_secure_storage: 11.2.0
  path_provider: 2.1.6
  file_picker: 13.3.3
  open_filex: 5.0.0
  record: 7.2.0
  just_audio: 0.10.6
  opus_codec: 3.0.5
  opus_codec_dart: 3.0.5
  flutter_pcm_sound: 3.3.3
  audio_session: 0.2.4

dev_dependencies:
  flutter_test:
    sdk: flutter
  flutter_lints: 6.0.0
```

Le [plugin BLE](https://pub.dev/packages/bluetooth_low_energy/versions/6.2.1) fournit les deux rôles et l’autorisation Android. Le QR Android est embarqué (`dev.steenbakker.mobile_scanner.useUnbundled=false`). [cryptography](https://pub.dev/packages/cryptography/versions/2.9.0) fournit les primitives ; [flutter_secure_storage](https://pub.dev/packages/flutter_secure_storage/versions/11.2.0) protège la clé du coffre via Keychain / Keystore. Aucun `permission_handler`, SDK Meshtastic distant ou serveur n’est requis. Le codec PhoneAPI utilisé est dans les sources.

## Compiler et exécuter

L’installation des outils et dépendances nécessite une connexion initiale. Les échanges de messages après installation n’en ont pas besoin.

```powershell
flutter pub get
flutter analyze
flutter test
flutter devices
flutter run -d IDENTIFIANT_DU_TELEPHONE
```

Dans le dossier de travail actuel, le SDK local se trouve sous `.tooling/flutter` :

```powershell
$env:PUB_CACHE = Join-Path (Get-Location) '.tooling/pub-cache'
$env:ANDROID_HOME = Join-Path (Get-Location) '.tooling/android-sdk'
.\.tooling\flutter\bin\flutter.bat run -d IDENTIFIANT_DU_TELEPHONE
```

Pour Android, installer Android Studio, le SDK et un JDK compatible avec le modèle Flutter utilisé. `flutter doctor -v` indique les composants manquants. `flutter build apk --release` génère une APK ; le projet utilise encore la signature de développement et doit recevoir une signature dédiée avant diffusion publique.

Pour iOS, utiliser **macOS + Xcode** localement ou sur le Mac hébergé, ouvrir `ios/Runner.xcworkspace`, configurer la Team et un Bundle ID disponible. Vérifier la capacité Keychain Sharing et `Runner/Runner.entitlements` pour les trois configurations. Exécuter sur iPhone réel. Ce projet sélectionne CocoaPods pour contourner le défaut du paquet Swift d’Opus 3.0.5 ; voir [le guide iPhone](docs/INSTALLATION_IPHONE.md). Une IPA iOS ne peut pas être construite directement sur cet hôte Windows.

Contrôles et aperçus :

```powershell
.\tool\check.ps1
.\tool\build_android.ps1
.\tool\verify_android.ps1
python tool/package_source.py
flutter test tool/preview_test.dart --update-goldens
```

Les captures de `artifacts/` proviennent de vrais widgets Flutter avec des contacts et messages de démonstration en mémoire. Le bundle Dart est un contrôle de compilation, **pas une APK/IPA**. Les SDK et caches ne sont pas inclus dans l’archive source. Les résultats exacts, signatures et limites de validation figurent dans `docs/VALIDATION.md`.

## Permissions Android exactes

Elles se trouvent dans `android/app/src/main/AndroidManifest.xml`, avant `<application>` :

```xml
<uses-feature android:name="android.hardware.bluetooth_le" android:required="true" />
<uses-permission android:name="android.permission.BLUETOOTH" android:maxSdkVersion="30" />
<uses-permission android:name="android.permission.BLUETOOTH_ADMIN" android:maxSdkVersion="30" />
<uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION" android:maxSdkVersion="30" />
<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" android:maxSdkVersion="30" />
<uses-permission android:name="android.permission.BLUETOOTH_SCAN"
    android:usesPermissionFlags="neverForLocation" />
<uses-permission android:name="android.permission.BLUETOOTH_CONNECT" />
<uses-permission android:name="android.permission.BLUETOOTH_ADVERTISE" />
<uses-feature android:name="android.hardware.camera" android:required="false" />
<uses-permission android:name="android.permission.CAMERA" />
```

Sur Android 12+, les trois permissions Bluetooth sont demandées à l’exécution. `SCAN` permet la découverte, `CONNECT` les échanges GATT et `ADVERTISE` l’annonce du téléphone. `neverForLocation` déclare que le scan n’est pas utilisé pour calculer une localisation.

Sur Android 7 à 11, le plugin 6.2.1 demande `COARSE_LOCATION` **et** `FINE_LOCATION`, d’où les deux entrées limitées à API 30. NexoBluth ne lit aucune coordonnée GPS. Il n’y a pas de permission de localisation en arrière-plan ni de service de premier plan dans cette version.

Le manifeste release `android/app/src/release/AndroidManifest.xml` supprime explicitement `INTERNET` lors de la fusion. Les manifestes **debug/profile** standards Flutter gardent l’accès nécessaire aux outils de développement. La lecture QR peut être évitée en saisissant le code de la carte de contact, donc la caméra n’est pas une fonctionnalité matérielle obligatoire. Référence : [permissions Bluetooth Android](https://developer.android.com/develop/connectivity/bluetooth/bt-permissions).

## Permissions iOS exactes

Dans `ios/Runner/Info.plist` :

```xml
<key>NSBluetoothAlwaysUsageDescription</key>
<string>NexoBluth utilise le Bluetooth pour découvrir des téléphones et boîtiers proches et échanger des messages chiffrés, sans Internet.</string>
<key>NSCameraUsageDescription</key>
<string>La caméra lit la carte de contact QR sur le téléphone de votre proche. Les images ne sont ni envoyées ni enregistrées.</string>
```

`NSBluetoothPeripheralUsageDescription` concerne les anciens déploiements avant iOS 13 ; le projet cible iOS 15+. Il ne demande ni permission de localisation ni accès au réseau local pour le BLE.

`UIBackgroundModes` n’est **pas activé**. Ajouter `bluetooth-central` et `bluetooth-peripheral` ne garantit ni une exécution permanente, ni une découverte iOS/Android identique en arrière-plan. Le code met volontairement le réseau en pause quand l’app est mise en arrière-plan. Référence : [comportement CoreBluetooth en arrière-plan](https://developer.apple.com/library/archive/documentation/NetworkingInternetWeb/Conceptual/CoreBluetooth_concepts/CoreBluetoothBackgroundProcessingForIOSApps/PerformingTasksWhileYourAppIsInTheBackground.html).

## Coffre, clés et sauvegardes

La clé AES du coffre réside dans le stockage sécurisé natif. Le contenu est enregistré dans deux instantanés authentifiés alternés, avec écriture temporaire puis renommage. Les clés d’identité, contacts, historiques et enveloppes ne sont jamais écrits en clair. Un échec de sauvegarde bloque les opérations suivantes jusqu’au redémarrage ; le relais n’envoie pas de confirmation de stockage.

Android : `allowBackup=false`, exclusions explicites dans `res/xml/backup_rules.xml` et `data_extraction_rules.xml`. iOS : `AppDelegate.swift` prépare le dossier via le canal `nexobluth/vault`, demande son exclusion des sauvegardes et utilise une protection après premier déverrouillage ; la clé est `first_unlock_this_device`. Ces contrôles natifs doivent encore être vérifiés sur appareils. Aucun export/récupération de clés n’est proposé. Perdre l’appareil ou désinstaller peut rendre les données irrécupérables. Une suppression d’historique est logique : l’ancien instantané peut subsister jusqu’à son remplacement, et les mémoires flash ne garantissent pas un effacement forensique.

Sources de configuration : [sauvegardes Android](https://developer.android.com/identity/data/autobackup), [exclusion Apple](https://developer.apple.com/documentation/foundation/urlresourcevalues/isexcludedfrombackup), [canaux Flutter iOS](https://docs.flutter.dev/platform-integration/platform-channels).

## Limites à connaître

- Sur Android et iOS, cette version suspend volontairement le réseau à l’arrière-plan et le reprend au retour si demandé. Un iPhone endormi n’est pas un relais permanent. Les enveloppes persistent sur disque.
- Le format cryptographique est spécifique à NexoBluth et **non audité**. Pas de Double Ratchet, de révocation distante ni de confidentialité persistante après compromission ultérieure de la clé privée statique du destinataire.
- Les métadonnées, la présence, les clés publiques et les identifiants stables sont observables. Les annonces de voisinage et accusés de dépôt ne prouvent pas l’identité d’un relais ; seul le reçu signé du destinataire confirme la livraison.
- Les relais peuvent mentir, supprimer ou retenir les paquets. Le TTL, les plafonds locaux et les signatures réduisent certains abus mais n’assurent ni anonymat, ni disponibilité, ni résistance générale aux attaques Sybil.
- Arrêter un envoi ou bloquer un contact n’efface pas les copies déjà parties. Le TTL limite la circulation chez les implémentations coopératives, pas la conservation par un destinataire malveillant.
- Meshtastic exige du matériel extérieur, un canal commun et une région radio correctement configurée. Le logiciel ne garantit ni portée ni conformité d’une installation donnée. Lire le [guide LoRa](docs/MESHTASTIC.md).

Pour les autres familles de transport et la question mondiale, voir [l’étude technique](docs/SOLUTIONS_MONDIALES.md).
