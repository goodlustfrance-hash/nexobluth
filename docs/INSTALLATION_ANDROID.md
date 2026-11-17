# Installer la version Android de développement

**Mise à jour 2.2 :** installer maintenant `artifacts/NexoBluth-v2.2-android.apk` sur les deux téléphones, sans désinstaller la 2.0/2.1. Elle conserve contacts, textes et fichiers et ajoute la permission Microphone. Suivre [VOIX.md](VOIX.md) pour enregistrer des vocaux et utiliser le talkie-walkie en direct. La procédure des fichiers ci-dessous reste valable avec cette version.

Fichier : `artifacts/NexoBluth-v2.2-android.apk`. Version 2.2.0+4, Android 7 / API 24 minimum, processeurs ARM 32/64 bits et x86_64. Le téléphone doit prendre en charge BLE central et périphérique. L’utilisateur a confirmé les textes avec la v2 sur Samsung S21 et Honor Magic. Les fichiers de la v2.1 attendent l’essai décrit ci-dessous.

## Mettre à jour le Samsung et le Honor

1. Copier **NexoBluth-v2.2-android.apk** sur les deux téléphones, par le même transfert Bluetooth qui a servi à la première installation ; l’USB est facultatif.
2. Ouvrir l’APK avec le gestionnaire de fichiers et choisir **Mettre à jour**. Ne pas désinstaller NexoBluth et ne pas effacer ses données. La version 2.2 garde le même identifiant Android et la même signature de développement ; elle conserve le coffre v2 des contacts et messages.
3. Ouvrir l’application sur les deux appareils et vérifier les contacts existants. Il n’est pas nécessaire de rescanner les QR si ces contacts sont toujours présents.
4. En cas de conflit de signature ou de refus de mise à jour, garder l’ancienne application et relever le message exact ; une désinstallation ferait perdre ses clés locales.

Installer le fichier `.apk`, pas le `.apk.sha256` (empreinte de contrôle), ni le ZIP des sources. Windows peut masquer l’extension et afficher simplement **NexoBluth-v2.2-android**.

## Tester les photos, documents et vidéos sans Internet

1. Mettre les deux téléphones en mode avion, couper Wi-Fi et données mobiles, puis réactiver Bluetooth. Les placer à environ un mètre, NexoBluth ouvert, écran déverrouillé. Choisir **Démarrer le réseau** sur chacun.
2. Sur le Samsung, ouvrir la conversation avec le Honor. Appuyer sur le **trombone**, choisir une petite photo locale (idéalement moins de 200 Ko pour ce premier essai), puis **Chiffrer et envoyer**.
3. Sur le Honor, vérifier le nom et la taille puis appuyer sur **Recevoir**. Le téléchargement commence seulement après cette acceptation.
4. Attendre **Reçu · intégrité vérifiée** sur le Honor et **Reçu et vérifié par le destinataire** sur le Samsung. Utiliser **Ouvrir** ou **Enregistrer** sur le Honor pour vérifier le contenu.
5. Faire le trajet inverse avec un petit PDF. Puis essayer une courte vidéo MP4 locale, de préférence moins de 1 Mo au début. La limite par fichier est 25 Mo ; aucune vitesse n’est garantie.
6. Tester le refus : proposer un autre fichier, puis **Refuser** sur l’autre téléphone. Il doit être refusé sans télécharger son contenu.
7. Tester la reprise sur un fichier plus grand : après le début de progression, couper Bluetooth sur le destinataire. Réactiver Bluetooth, revenir à NexoBluth et redémarrer les réseaux si nécessaire. Après reconnexion, le transfert doit reprendre avec les blocs déjà conservés.
8. Refaire ce test en fermant complètement puis en rouvrant l’application destinataire. Vérifier la progression reprise et le reçu final. Ne jamais effacer les données pendant ce test.
9. Essayer **Pause**, attendre quelques secondes puis **Reprendre**. La pause locale survit à un redémarrage. La durée d’envoi choisie dans Réglages continue à s’écouler pendant la pause.

Ne pas accepter un nom ou une taille inattendus. **Ouvrir/Enregistrer remet une copie déchiffrée hors du coffre** : l’interface le signale avant de continuer. Les téléchargements ne passent pas par LoRa ou par un troisième téléphone relais. Le sélecteur système ne doit choisir que des fichiers déjà présents sur le téléphone pour cet essai hors ligne.

Si le trombone n’apparaît pas, vérifier que les **deux** téléphones ont reçu la 2.2. Si l’offre apparaît mais n’avance pas, vérifier « Recevoir », les éventuelles pauses sur les deux appareils, leur proximité et leur présence au premier plan. Une vidéo longue peut nécessiter beaucoup de temps ; valider d’abord une petite photo et un PDF. Noter les tailles, modèles, versions Android et éventuels messages d’erreur pour le diagnostic.

## Installation manuelle

1. Copier l’APK sur le téléphone par USB ou par le moyen de transfert de votre choix.
2. Ouvrir ce fichier avec le gestionnaire de fichiers Android. Si Android le demande, autoriser temporairement l’installation depuis cette application, puis installer NexoBluth.
3. Ouvrir NexoBluth. Son premier lancement crée une identité et un coffre locaux.
4. Dans Réglages, choisir son nom. Afficher sa carte avec l’icône QR. Chaque interlocuteur doit scanner la carte de l’autre et comparer les empreintes. La caméra est facultative : le code public peut être copié/saisi.
5. Activer Bluetooth et appuyer sur Démarrer le réseau. Accepter les permissions Bluetooth. Sur Android 7–11, le scan demande aussi les permissions de localisation ; l’application ne lit pas le GPS.
6. Garder les deux applications ouvertes, sélectionner le contact et envoyer du texte. « Reçu par le destinataire » confirme le reçu cryptographique de l’autre application, pas une lecture humaine.

Après installation, le mode avion avec Bluetooth réactivé permet de tester le fonctionnement sans Internet. Le manifeste release ne possède pas la permission INTERNET.

## Installation depuis le poste de développement

Téléphone connecté en USB avec débogage USB autorisé :

```powershell
.\.tooling\android-sdk\platform-tools\adb.exe devices
.\.tooling\android-sdk\platform-tools\adb.exe install -r artifacts/NexoBluth-v2.2-android.apk
```

Avec plusieurs téléphones, sélectionner explicitement le numéro de série : `adb -s NUMERO install -r artifacts/NexoBluth-v2.2-android.apk`.

`-r` conserve normalement les données lors d’une mise à jour portant la même signature. **Ne pas désinstaller pour contourner un conflit de signature** si l’identité et les messages doivent être conservés : cette version n’a pas de récupération par serveur. La signature actuelle est une signature de développement ; une stratégie de signature durable est nécessaire avant distribution publique.

## Tester les messages hors ligne

Avant de passer à trois appareils, valider le parcours à deux téléphones ci-dessous.

### Test à deux téléphones, sans Internet

Appeler les téléphones A et B ; les placer à environ un mètre, écrans déverrouillés. Installer la même APK sur les deux. Aucun boîtier Meshtastic n’est nécessaire et l’option d’envoi LoRa reste désactivée.

1. Sur chacun : ouvrir Réglages et choisir un nom distinct, par exemple « Téléphone A » et « Téléphone B ».
2. A affiche sa carte QR ; B choisit Scanner un contact, vérifie l’empreinte et ajoute A. Inverser ensuite les rôles : A doit aussi ajouter B. Sans cet échange dans les deux sens, les messages d’un expéditeur inconnu sont refusés.
3. Sur les deux appareils : activer le mode avion, vérifier que Wi-Fi et données mobiles sont désactivés, puis réactiver uniquement Bluetooth. Ne pas activer de partage de connexion USB. Sur Android 7–11, autoriser la localisation nécessaire au scan et, si nécessaire, activer son service système. Cela ne nécessite pas de connexion Internet.
4. Revenir à NexoBluth sur chacun et choisir Démarrer le réseau. Accepter la permission Bluetooth / Appareils à proximité. Garder l’application ouverte. Attendre jusqu’à une minute que chacun indique au moins un voisin connecté.
5. A ouvre la conversation avec B et envoie « Test A vers B sans Internet 01 ». Vérifier son affichage sur B, puis le statut **Reçu par le destinataire** sur A. « Copié chez un voisin » seul ne valide pas le test de livraison.
6. B répond « Réponse B vers A sans Internet 02 ». Vérifier le texte sur A et la confirmation finale sur B.
7. Test de coupure : sur B, mettre le réseau en pause. Sur A, envoyer « Message en attente 03 ». Il doit rester sans confirmation finale. Relancer le réseau de B et attendre la reconnexion : le message doit arriver une seule fois, puis être confirmé sur A.
8. Pour tester la persistance, répéter l’étape 7 mais fermer complètement puis rouvrir NexoBluth sur A avant de relancer B. Ne pas effacer les données de l’app. Après réouverture, démarrer à nouveau les réseaux et vérifier la livraison.

Noter le modèle et la version Android de chaque téléphone, le nombre de voisins, les textes reçus, les statuts et toute erreur affichée. Les étapes ci-dessus sont un protocole à exécuter : elles ne constituent pas un résultat observé sur appareils.

Si aucun voisin n’apparaît : vérifier les permissions, revenir au premier plan, mettre les deux réseaux en pause puis les redémarrer et patienter une minute. Si le téléphone affiche une erreur de rôle BLE non pris en charge, relever le modèle ; rapprocher les appareils ne corrige pas une limitation matérielle. Si les voisins apparaissent mais pas le texte, vérifier d’abord l’ajout réciproque des cartes et l’absence de blocage du contact.

### Test à trois téléphones

Sur un troisième téléphone B, activer Réglages → Aider en devenant relais. B n’a pas besoin des cartes privées ou des contacts de A et C. A et C échangent leurs cartes publiques, puis A remet un message à B. Fermer et rouvrir B, le déplacer à proximité de C, puis le ramener vers A pour transporter le reçu. Garder l’app ouverte pendant chaque rencontre.

Les messages persistent en dehors de ces rencontres, mais le téléphone ne relaie pas activement quand l’app est suspendue. Le protocole ne garantit pas de chemin entre deux points éloignés.

Pour le matériel LoRa ultérieur, suivre `MESHTASTIC.md`. Pour iOS, compiler le dossier `ios/` sur un Mac avec Xcode et une signature Apple appropriée ; cette APK Android ne s’installe pas sur iPhone.
