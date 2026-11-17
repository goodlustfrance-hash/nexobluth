# Fichiers chiffrés — NexoBluth 2.2

La version 2.2 ajoute les fichiers audio M4A, AAC, MP3, WAV et OGG, ainsi que l’enregistrement et le lecteur intégrés. Voir [VOIX.md](VOIX.md). Les transferts sont suspendus pendant le talkie-walkie direct, puis reprennent à sa fermeture. Le protocole des pièces jointes ci-dessous reste compatible avec la 2.1 pour les formats précédents.

## Utilisation

Mettre à jour les deux téléphones vers 2.2. Dans une conversation, appuyer sur le trombone, choisir un fichier local puis « Chiffrer et envoyer ». Le destinataire voit le nom et la taille et choisit « Recevoir » ou « Refuser ». Après validation complète, « Ouvrir » remet une copie déchiffrée à une application du téléphone ; « Enregistrer » permet d’en choisir la destination.

Les photos JPEG/PNG/WebP/GIF/HEIC/HEIF, documents PDF/TXT/CSV/Word/Excel/PowerPoint/ODT/ODS et vidéos MP4/MOV/M4V/WebM/3GP/MKV sont autorisés par extension. Ce filtre n’est pas une analyse antivirus et ne garantit pas qu’un lecteur adapté est installé. Sur iOS, ce sélecteur utilise Fichiers ; une photo de la photothèque peut d’abord être enregistrée dans Fichiers. Aucun accès général à toute la photothèque n’est demandé.

- **25 Mio (26 214 400 octets) maximum par fichier**, affichés « Mo » dans l’interface. Fichiers vides refusés. Pas de compression automatique ; choisir une courte vidéo ou une photo réduite pour le premier essai.
- Deux contacts à portée directe Bluetooth, app ouverte et écrans déverrouillés. Internet, Wi-Fi et données mobiles peuvent rester coupés. Les fichiers d’un fournisseur cloud doivent déjà être téléchargés localement.
- Le transfert attend la prochaine rencontre directe si le contact n’est pas là. Les blocs validés restent sur disque après une coupure, une pause ou un arrêt forcé. Après réouverture, redémarrer le réseau sur les deux téléphones. Une reprise dépend toujours du retour du contact et du délai d’envoi.
- La durée d’envoi reprend le réglage des textes : 1 h, 24 h ou 7 jours. Le délai porte sur la possibilité de livrer, pas sur l’effacement des fichiers déjà reçus.
- Jusqu’à 32 fichiers non supprimés/actifs, réserve de 200 Mio de données chiffrées ; les fichiers proposés non acceptés ne réservent pas leur taille complète. Les marqueurs de refus/suppression sont bornés à 256 et restent jusqu’à l’expiration pour éviter la réapparition d’une offre.
- Les copies locales peuvent être supprimées depuis la bulle après la fin ou l’arrêt du transfert. « Nettoyer l’historique des textes » ne touche pas aux fichiers.
- Les textes gardent leur maillage ; **aucun fichier n’est envoyé par les relais ou LoRa**. Une vidéo de plusieurs Mo peut être très lente en BLE. Aucun débit ni délai sur les modèles Samsung/Honor n’a encore été mesuré.

## Structure

`lib/files/attachment.dart` : manifeste borné, noms sûrs, chiffrement des blocs, modèles d’état.

`lib/files/blob_store.dart` : import en flux, fichiers chiffrés, récupération de préfixe, vérification SHA-256, export temporaire.

`lib/files/attachment_manager.dart` : consentement, sessions, demandes/accusés authentifiés, reprise, quota, annulation et expiration.

`lib/ui/attachment_card.dart` et `lib/ui/mesh_home.dart` : trombone, confirmation d’envoi, progression, boutons de réception, pause/reprise, ouverture et export.

Le coffre v2 de l’identité, des contacts et des textes garde ses noms, sa clé et son domaine AEAD. Le nouvel état vit dans `nexobluth2/files/state0|state1`, chiffré avec la clé native existante et l’AAD distinct `NexoBluth/files/state/v1`. Les blobs sont dans `files/blobs/<id>.bin`. Aucun nom distant n’est utilisé comme chemin interne. Les fichiers de préparation orphelins sont nettoyés au démarrage. Un échec du coffre des fichiers désactive cette fonction sans réinitialiser le coffre des textes.

## Chiffrement et intégrité

Une clé aléatoire de 256 bits et un sel de 128 bits sont créés pour chaque fichier. HKDF-SHA256 dérive deux clés avec des domaines séparés : contenu AES-256-GCM et contrôle HMAC-SHA256. Chaque bloc de 4 096 octets reçoit un nonce aléatoire de 96 bits et un tag de 128 bits. L’AAD inclut le domaine, le sel, la taille totale et l’index. Le dernier bloc peut être plus court.

L’import lit la source en flux une seule fois, chiffre ses blocs et calcule son SHA-256. Le manifeste JSON (version, nom, taille, taille de bloc, SHA-256, clé, sel) est scellé par X25519/HKDF/AES-GCM au destinataire et signé Ed25519 par l’expéditeur, dans une enveloppe de type 3. L’ID est dérivé du contenu signé de cette enveloppe. Le nom, la clé de fichier et son empreinte ne sont donc pas transmis en clair.

Les primitives sont celles de `cryptography` 2.9.0. La conception reste un protocole applicatif non audité. Comme pour les textes v2, une compromission ultérieure de la clé X25519 du destinataire peut permettre de déchiffrer des manifestes enregistrés auparavant : il n’y a pas de ratchet ni de confidentialité persistante complète. Les identifiants, volumes et rythmes radio restent observables.

## Protocole direct v1

Les types 8/9/10 sont ignorés par le routeur des textes avant son budget de messages. Le gestionnaire de fichiers n’accepte que les voisins `Bearer.bluetooth` et sélectionne l’identifiant BLE du contact destinataire. Les offres d’inconnus, de contacts bloqués ou provenant d’un autre identifiant de voisin sont refusées. Le Hello BLE seul n’est pas une authentification ; les signatures, AEAD et MAC protègent le contenu et les contrôles.

| Type | Contenu après le premier octet |
|---|---|
| 8 — offre | challenge de session 16 octets, enveloppe signée et scellée |
| 9 — données | ID 16, index uint32 BE, challenge 16, nonce/ciphertext/tag du bloc |
| 10 — contrôle | ID 16, opération 1, index uint32 BE, challenge 16, HMAC-SHA256 32 |

Opérations de contrôle : 1 demande du prochain bloc, 2 fichier intégralement vérifié, 3 refus, 4 arrêt, 5 pause. Le MAC couvre tout le contrôle et un domaine directionnel (`to-sender` ou `to-recipient`) afin d’empêcher les réflexions. Le challenge est renouvelé à la nouvelle session de l’expéditeur ; un ancien contrôle authentifié ne suffit pas à relancer un transfert dans une nouvelle session.

Le destinataire demande un bloc à la fois. Il vérifie l’AEAD avant de l’ajouter et de vider le tampon disque (`flush`) ; seulement ensuite il demande l’index suivant. Les instantanés enregistrent la progression tous les 16 blocs et à chaque changement d’état. Au redémarrage, la longueur du fichier chiffré détermine les blocs réellement conservés ; une écriture partielle terminale est tronquée. Les blocs conservés sont tous revérifiés lors de la vérification finale et à chaque export.

La réception complète exige taille exacte, vérification de tous les tags et SHA-256 du fichier entier. L’état est sauvegardé avant l’envoi du reçu final authentifié. La perte de ce reçu est réparée lorsque l’expéditeur représente son offre. Les erreurs de coffre arrêtent les échanges, sans accusé prétendant une sauvegarde réussie. Les paquets de fichier font moins de 4 200 octets et utilisent la fragmentation BLE existante, y compris au MTU minimum. File d’entrée de 16 tâches maximum, 900 paquets/minute/voisin ; requêtes ou offres réessayées après au moins 15 secondes d’inactivité.

## Copies déchiffrées et permissions

Le sélecteur système accorde l’accès au fichier choisi. Les permissions globales `READ_EXTERNAL_STORAGE`, `WRITE_EXTERNAL_STORAGE` et `READ_MEDIA_*` ajoutées par des dépendances sont supprimées du manifeste final. Android expose uniquement le sous-dossier privé `cache/nexobluth_views/` via un FileProvider non exporté et une autorisation URI temporaire. Le coffre et ses clés ne sont pas exposés par ce provider. La permission INTERNET reste supprimée en release.

« Ouvrir » crée une copie temporaire après vérification ; elle est nettoyée au prochain démarrage de l’application. « Enregistrer » supprime sa copie temporaire après le sélecteur, mais conserve bien sûr le fichier exporté dans la destination choisie. L’application qui ouvre le fichier peut en conserver sa propre copie. Le sélecteur peut aussi présenter un fournisseur cloud : la confidentialité de cette destination dépend du choix de l’utilisateur. Une confirmation explique cette sortie du coffre avant l’ouverture ou l’export. Les caches d’import du sélecteur sont nettoyés après préparation. Une suppression de fichier ne garantit pas un effacement physique des cellules flash.

## Essais

`test/attachment_test.dart` couvre chiffrement et consentement pour trois extensions, tailles, sources modifiées, altérations de blocs, substitution/index erroné, interruption, queue partielle, redémarrage, faux reçu, réflexion, ancienne session, pause/reprise, reçu perdu, hash global erroné, erreurs de stockage, blocage/refus, coexistence avec les textes et mise à jour du coffre v2. `test/attachment_widget_test.dart` exerce la réception et ses boutons sur 360 × 760.

Ces échanges utilisent les véritables primitives et fichiers sur disque avec un transport simulé fragmenté à 20 octets. Ils ne remplacent pas les essais GATT sur Samsung/Honor, ni CoreBluetooth sur iPhone. Le guide de terrain est dans [INSTALLATION_ANDROID.md](INSTALLATION_ANDROID.md).
