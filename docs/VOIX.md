# NexoBluth 2.2 — vocaux et talkie-walkie

## Installer et essayer

Installer `artifacts/NexoBluth-v2.2-android.apk` sur **les deux téléphones**, comme mise à jour de la 2.0/2.1, sans désinstaller ni effacer les données. L’identifiant Android et la clé de signature sont conservés. La nouvelle permission Microphone est demandée uniquement quand l’utilisateur l’active.

Mettre le Samsung S21 et le Honor Magic à environ un mètre, passer en mode avion, couper Wi-Fi et données mobiles, puis réactiver Bluetooth. Ouvrir NexoBluth sur les deux téléphones et démarrer leur réseau. Garder les écrans déverrouillés. Les contacts déjà échangés restent utilisables.

### Un vocal enregistré

1. Ouvrir la conversation et toucher l’icône microphone près du champ de texte.
2. Choisir **Autoriser le microphone** si demandé.
3. Maintenir **Maintenir pour enregistrer**, dire une phrase de deux ou trois secondes, puis relâcher. L’envoi est préparé automatiquement. Un glissement vers la gauche de plus de 80 points annule la prise ; une pression de moins de 0,5 seconde n’est pas envoyée.
4. Sur l’autre téléphone, accepter la pièce jointe audio avec **Recevoir**. Après vérification, choisir **Écouter le vocal** dans la conversation. Le lecteur permet la pause et affiche la position.
5. Répondre dans l’autre sens. Vérifier les statuts de réception et le son sur les deux téléphones.

Chaque prise dure au maximum **60 secondes**. Le vocal est encodé en AAC-LC/M4A, 16 kHz mono, débit demandé de 24 kbit/s (l’encodeur natif peut adapter le débit). Une minute reste ainsi beaucoup plus légère qu’un fichier vidéo ; aucune vitesse BLE n’est garantie. Les fichiers audio locaux M4A, AAC, MP3, WAV et OGG peuvent aussi être sélectionnés par le trombone.

La transmission utilise les pièces jointes AES-GCM de la 2.1 : acceptation explicite, progression, reprise après coupure, conservation chiffrée et délai d’envoi des réglages. Le fichier attend une prochaine **connexion Bluetooth directe** ; il n’est pas porté par les relais ou LoRa. Les deux téléphones doivent être en 2.2 pour interpréter les nouvelles extensions audio.

### Le talkie-walkie en direct

1. Dans la conversation, toucher l’icône talkie/voix située **en haut à droite**. Le contact doit déjà être connecté en Bluetooth.
2. Sur le destinataire, ouvrir **Invitation talkie-walkie** depuis l’accueil ou la conversation, puis **Accepter le direct**. Cette acceptation autorise la lecture de la voix du contact sur le haut-parleur ; elle n’ouvre pas votre microphone.
3. Attendre **Canal prêt**, puis utiliser **Activer mon micro** si nécessaire.
4. Maintenir **Maintenir pour parler**, attendre l’indication **Votre microphone est ouvert**, puis parler. Relâcher pour laisser répondre l’autre personne. Le son est transmis pendant la prise, sans attendre un fichier complet.
5. Répéter dans l’autre sens. Un seul interlocuteur dispose du tour de parole. Une prise dure au maximum **30 secondes** ; une session dure au maximum **15 minutes**.
6. Choisir **Terminer le direct** pour couper le canal. Revenir à la conversation relâche le micro mais laisse la session ouverte pour écouter ; le bandeau permet de retrouver ses commandes.

Le direct est une fonction de développement à valider sur le matériel. Une faible MTU, des interférences, la distance ou un intervalle de connexion lent peuvent produire des trous audio. Le logiciel abandonne les fragments devenus trop anciens pour éviter d’accumuler plusieurs secondes de retard. L’interface signale les pertes côté émission ; cela ne mesure pas toute la qualité audio. Rapprocher les appareils ou utiliser les vocaux enregistrés si le direct est haché. Aucun engagement de latence, débit, portée ou compatibilité avec un casque n’est fait.

Pendant une session, les transferts de fichiers sont suspendus puis reprennent à sa fermeture. Les textes gardent leur fonctionnement. **Pas de direct sur LoRa, pas de relais multi-saut pour la voix, pas d’appel simultané dans les deux sens et pas d’audio en arrière-plan.** Sortir de l’application ou perdre la liaison termine le direct ; il faut accepter une nouvelle invitation après reconnexion. Un contact silencieux pendant plus de dix secondes ou une invitation sans réponse pendant 45 secondes ferme le canal. Le micro est arrêté au relâchement, à l’interruption audio, à la fermeture et au blocage du contact.

## Essais de coupure et de confidentialité

- Pendant un vocal, annuler par glissement ou passer à une autre application : aucune prise annulée ne doit être envoyée. Refuser la permission micro puis réessayer après l’avoir autorisée dans les paramètres.
- Pendant le direct, relâcher : l’indicateur de micro et la capture doivent s’arrêter. Faire une pression très rapide, puis un glissement d’annulation. Essayer de parler simultanément sur les deux téléphones : un seul doit obtenir le tour.
- Couper Bluetooth sur un téléphone : la session doit se fermer, sans redémarrer automatiquement le micro après reconnexion. Relancer une invitation pour continuer.
- Bloquer le contact, refuser une invitation et annuler une invitation immédiatement après l’avoir émise. Aucun de ces cas ne doit commencer un enregistrement.
- Vérifier le haut-parleur, les deux sens de transmission, la qualité et les éventuels trous audio. Relever le modèle exact du Honor, les versions Android et les tailles de vocaux pour toute anomalie.

## Données et protocole

Les notes passent temporairement par un fichier M4A dans le cache privé pendant la capture. Après chiffrement, annulation ou interruption, ce fichier est supprimé ; les restes d’un arrêt brutal sont nettoyés au démarrage suivant. La lecture dans NexoBluth déchiffre une copie temporaire dans un sous-dossier privé distinct du FileProvider, puis la supprime à l’arrêt ou en fin de lecture. Une seule lecture est active à la fois. L’export volontaire reste possible et remet une copie déchiffrée à la destination choisie. Une suppression logique ne garantit pas un effacement physique de la mémoire flash.

Le direct utilise Opus mono à 16 kHz, trames de **40 ms / 640 échantillons**, au plus 100 octets comprimés par trame. `record` fournit le PCM du micro, `opus_codec` charge libopus, `opus_codec_dart` encode/décode et `flutter_pcm_sound` nourrit le haut-parleur. Les trames audio ne sont pas enregistrées dans le coffre ni dans un fichier audio. Les paquets audio et contrôles sont ignorés par le routeur des textes.

Une invitation est une enveloppe **type 4**, signée Ed25519 et scellée au contact par X25519/HKDF/AES-GCM. Elle contient une clé aléatoire de session de 32 octets et le codec fixé. Durée de validité : 60 secondes. Le destinataire répond avec un nonce aléatoire de 16 octets et un HMAC directionnel prouvant sa possession de la clé ; la confirmation et son accusé terminent la négociation. Aucune sortie audio n’est préparée avant acceptation explicite. Le micro nécessite en plus une permission déjà accordée et une pression maintenue.

| Paquet | Format |
|---|---|
| 11 : invitation | enveloppe scellée et signée |
| 12 : contrôle | ID de session 16, opération 1, compteur 4, nonce destinataire 16, tour 4, propriétaire du tour 1, HMAC-SHA256 32 |
| 13 : audio | ID de session 16, compteur 4, tour 4, ciphertext Opus 1–100, tag AES-GCM 16 |

Chaque format commence par son octet de type ; les entiers sont big-endian. Deux clés AES de direction sont dérivées par HKDF-SHA256 avec l’ID de session, le nonce frais et des domaines distincts. Les en-têtes sont authentifiés et les nonces AES dérivent du compteur monotone, avec arrêt avant débordement. Les contrôles possèdent leur propre compteur et leur domaine directionnel. Rejeux, réflexions, ancien tour, mauvaise session et tags invalides ne sont pas joués. Une annulation émise avant que l’appelant connaisse le nonce du destinataire utilise un nonce nul dans le contrôle HMAC, valable uniquement pour fermer la session identifiée.

L’appelant arbitre les tours ; les accords de tour sont confirmés et réessayés. Un seul paquet audio sortant est en vol ; les nouvelles trames en surplus sont écartées. La file entrante est bornée à 16 tâches, les trames sont écartées si quatre tâches attendent déjà ou après 300 ms d’attente locale. Le tampon haut-parleur est également borné. Les invitations sont limitées à 16/minute/voisin, acceptées uniquement de contacts connus non bloqués à portée BLE directe ; les invitations déjà vues sont retenues temporairement en mémoire.

Ce protocole demeure non audité. Comme les enveloppes précédentes, il ne fournit pas une confidentialité persistante complète contre une compromission ultérieure de la clé privée du destinataire et l’enregistrement préalable des invitations. Les tailles, horaires et identifiants de trafic ne sont pas masqués.

## Dépendances et plateformes

Versions exactes ajoutées : `record: 7.2.0`, `just_audio: 0.10.6`, `opus_codec: 3.0.5`, `opus_codec_dart: 3.0.5`, `flutter_pcm_sound: 3.3.3`, `audio_session: 0.2.4`. Le backend Android Opus compile la source officielle libopus 1.5.2 avec alignement ELF 16 Kio. Le test codec sur Windows charge le binaire fourni par le même package ; cela ne valide pas la capture/sortie native Android ou iOS.

Le projet adapte le `compileSdk` du plugin PCM à 36 via `finalizeDsl` dans `android/build.gradle.kts`, car sa valeur 33 est trop ancienne pour les dépendances AndroidX de Flutter. Le cache Pub n’est pas modifié. Sur iOS, la session audio active le haut-parleur par défaut pour le direct ; le lecteur de vocaux restaure ensuite la configuration de lecture.

Permissions : Android `RECORD_AUDIO`, iOS `NSMicrophoneUsageDescription`. Pas de service micro en arrière-plan, pas de mode audio iOS en arrière-plan. `just_audio` lit seulement des fichiers locaux, sans URL ni proxy HTTP. La permission INTERNET reste supprimée de l’APK release. Les sources iOS sont fournies, mais une compilation et des essais sur Mac/iPhone restent nécessaires.

Références des bibliothèques : [record](https://pub.dev/packages/record/versions/7.2.0), [just_audio](https://pub.dev/packages/just_audio/versions/0.10.6), [opus_codec](https://pub.dev/packages/opus_codec/versions/3.0.5), [flutter_pcm_sound](https://pub.dev/packages/flutter_pcm_sound/versions/3.3.3).
