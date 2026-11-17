# NexoBluth — architecture de la version BLE

Cette version contient le code du chat direct entre **deux téléphones**, en premier plan. Elle n’est ni un client Bitchat compatible, ni un réseau mondial. Les extensions envisagées sont séparées dans [SOLUTIONS_MONDIALES.md](SOLUTIONS_MONDIALES.md).

## Organisation et ordre de lecture

```text
lib/
  main.dart                    Démarrage Flutter
  core/
    invitation.dart            Secret aléatoire et identifiant public du salon
    framing.dart               Fragmentation et réassemblage bornés
    session_crypto.dart        HMAC, HKDF et AES-256-GCM
  ble/
    chat_link.dart             Interface de transport binaire
    ble_transport.dart         Central + périphérique GATT, scan, connexion
  chat/
    chat_session.dart          Authentification, messages, ACK, retransmissions
    chat_controller.dart       Cycle de vie de la conversation et erreurs
  ui/
    nexo_app.dart              Accueil, invitation, recherche, chat
    invitation_scanner.dart    Lecture locale des invitations QR
android/                       Projet natif Android, Kotlin et permissions
ios/                           Projet natif iOS, Swift et permissions
test/                          Tests crypto, protocole, fragmentation, interface
```

```mermaid
flowchart TD
    UI[Interface Flutter en français] --> Controller[ChatController]
    Controller --> Session[ChatSession : authentification et ACK]
    Session --> Crypto[SessionCrypto : AES-GCM]
    Session --> Link[ChatLink]
    Link --> BLE[BleTransport]
    BLE --> Frames[Fragmentation bornée]
    BLE --> Central[Central : scan et écritures GATT]
    BLE --> Peripheral[Périphérique : publicité GATT et notifications]
    Central <--> OS[Android Bluetooth / iOS CoreBluetooth]
    Peripheral <--> OS
```

## Étape 1 — découverte et connexion BLE

Le bouton « Créer une conversation » génère une invitation. Le téléphone devient **périphérique**. Il expose un service GATT dont l’UUID de 128 bits est propre au salon, puis annonce uniquement cet UUID. Cela tient dans une publicité BLE classique, sans exposer la clé, le nom de la personne ou le texte.

Le téléphone qui reçoit l’invitation devient **central**. Il recherche pendant 25 secondes les publicités correspondant à l’UUID du salon. L’utilisateur sélectionne le téléphone trouvé. L’application se connecte, découvre le service et ses caractéristiques, puis active les notifications.

Chaque installation peut jouer les deux rôles, mais **un seul rôle à la fois** dans cette version. L’emploi simultané des rôles pour un maillage multi-utilisateur reste à développer et tester.

| Élément GATT | UUID / propriété | Sens |
|---|---|---|
| Service | UUID public aléatoire du salon | Annonce et découverte |
| RX | `270b1001-3930-4d46-a7c2-339d0e00c001` / `write` | Central → périphérique |
| TX | `270b1002-3930-4d46-a7c2-339d0e00c001` / `notify` | Périphérique → central |

Les écritures utilisent `withResponse`. Ce retour ATT confirme un fragment radio ; seul un ACK applicatif chiffré confirme le message déchiffré. Le transport sérialise les opérations pour éviter des transactions GATT concurrentes. Sur iOS, le périphérique observe les abonnements aux notifications ; il ne s’appuie pas sur l’événement de connexion périphérique disponible uniquement sur Android dans ce plugin. Un heartbeat détecte aussi un interlocuteur silencieux.

## Étape 2 — découpage des messages

Le MTU ATT minimum de 23 octets laisse 20 octets utiles. La taille est obtenue avec `getMaximumWriteLength` ou `getMaximumNotifyLength`, puis limitée à 180 octets. Aucun appel Android-only `requestMTU` n’est exécuté sur iOS.

Chaque fragment a un en-tête de 10 octets, big-endian : magic `0x4e`, version `1`, identifiant de paquet uint32, index uint16 et nombre de fragments uint16. Les paquets sont limités à 8 192 octets. Le réassemblage accepte les fragments désordonnés et les doublons identiques, limite à quatre paquets incomplets et expire les paquets incomplets après 15 secondes sans nouveau fragment (ou 120 secondes au total). Le chiffrement est fait **avant** la fragmentation ; les en-têtes de fragments ne sont pas secrets.

## Étape 3 — invitation et authentification

Une invitation contient `NXB1-` suivi du Base64URL de 16 octets publics de salon et de 32 octets secrets. Elle est générée avec `Random.secure`. Le QR contient exactement cette invitation. Il doit être montré à l’interlocuteur voulu ; toute personne qui le photographie obtient le secret.

Le secret n’est jamais annoncé ou envoyé par BLE. Un mot de passe court ou un PIN à six chiffres ne le remplace pas.

Protocole v1 :

1. Le central envoie `0x01 || C`, avec C = défi aléatoire de 32 octets.
2. L’hôte génère H = 32 nouveaux octets et répond `0x02 || H || preuve_hôte`.
3. La preuve est HMAC-SHA256 sur un domaine contenant la version, le rôle, le salon, C et H, avec la clé de l’invitation. Le central la vérifie et renvoie `0x03 || preuve_client`, avec un rôle distinct.
4. Les deux côtés dérivent deux clés AES distinctes via HKDF-SHA256, pour hôte→central et central→hôte. Le sel contient salon, C et H ; les labels incluent version et direction.
5. L’hôte envoie `ready` chiffré ; le central répond `ready-ack` chiffré. L’interface autorise les messages après validation. L’authentification expire après 20 secondes ; une perte pendant cette phase demande une reconnexion explicite.

Les clés par direction empêchent qu’un paquet émis soit accepté en retour. Les deux défis changent à chaque connexion ; un paquet d’une ancienne session ne s’authentifie pas dans la nouvelle.

## Étape 4 — chiffrement et réception

Un paquet applicatif contient `0x20 || compteur_uint32 || ciphertext || tag_GCM_16_octets`. Le nonce GCM de 12 octets est huit octets nuls suivis du compteur, qui commence à 1 et ne revient jamais à zéro sous une même clé. Une nouvelle connexion dérive une nouvelle clé. Le compteur ne peut pas déborder.

Les données authentifiées additionnelles contiennent le salon, les deux défis et l’en-tête. Le compteur reçu n’avance qu’après vérification du tag. Les compteurs anciens ou dupliqués sont rejetés. La file d’émission garantit que l’ordre d’envoi suit l’ordre de chiffrement.

Les objets JSON chiffrés ont les types `text`, `ack`, `ping`, `pong`, `ready`, `ready-ack`. Les messages texte incluent un ID aléatoire de 128 bits. Le destinataire déduplique cet ID et accuse de nouveau réception si un renvoi valide arrive. Au maximum trois tentatives sont faites ; chacune utilise un nouveau compteur GCM. Après absence d’ACK, l’interface indique **« Réception non confirmée »**, car le correspondant a peut-être reçu le texte mais son ACK a été perdu.

## Étape 5 — interface et cycle de vie

- Interface en français, thème sombre, création/rejoindre, QR et saisie manuelle, liste des appareils, bulles et statut d’envoi.
- Pas de compte, adresse e-mail, numéro de téléphone, base distante, analytics applicatifs ou téléchargement de police.
- Les messages, les clés et l’invitation restent en mémoire. Quitter la conversation les abandonne ; aucune persistance de l’historique n’est implémentée.
- Deux téléphones, texte uniquement, 2 048 octets UTF-8 par message, 500 messages par session. Photos, audio, groupes, relais et réception application fermée ne sont pas implémentés.
- Le passage en arrière-plan termine la session BLE. Un état `inactive` temporaire, notamment un dialogue de permission, ne la termine pas.
- La reconnexion recommence l’authentification avec de nouveaux défis. Les messages de la session précédente ne sont pas réémis automatiquement.
- La caméra est activée uniquement sur l’écran de lecture QR ; le moteur Android est embarqué, pas téléchargé à la première lecture.

## Garanties et limites de sécurité

AES-GCM et HKDF viennent de `cryptography`, sans implémenter les primitives à la main. Le protocole d’assemblage est propre à ce prototype et n’a pas fait l’objet d’un audit indépendant. Les tests ne constituent pas une certification de sécurité.

Ce protocole à clé prépartagée **n’apporte pas de confidentialité persistante (forward secrecy)** : si le secret d’invitation est récupéré et si les échanges radio anciens ont été enregistrés, leurs clés peuvent être redérivées. Une évolution grand public doit utiliser un protocole éprouvé d’échange authentifié avec clés éphémères et ratchet, vérifié indépendamment.

L’identité authentifiée est la possession de l’invitation, pas une identité civile ou un téléphone unique. Aucune protection contre un téléphone compromis, une caméra filmant l’écran ou un clavier tiers n’est promise. L’effacement sécurisé des copies mémoire n’est pas garanti par le garbage collector Dart. La présence radio, les timings et tailles restent observables. Un appareil hostile peut brouiller la radio, monopoliser une connexion ou déclencher une fermeture ; le chiffrement ne résout pas le déni de service.

**Ne jamais étendre ce système à un maillage en distribuant la même clé aux relais.** Les relais doivent transporter une enveloppe chiffrée pour le destinataire final sans posséder sa clé.

## Vérification sur téléphones physiques

Exécuter les scénarios Android↔Android, Android hôte↔iOS central, iOS hôte↔Android central et iOS↔iOS. Commencer à moins de deux mètres. Activer le mode avion puis réactiver le Bluetooth ; conserver Wi-Fi et données mobiles désactivés. Une ancienne version d’Android peut exiger que le service de localisation système reste activé pour le scan.

Vérifier : première autorisation, refus puis réglages, QR, clé erronée, texte français/arabe/emoji, message long, messages simultanés, rupture de portée, Bluetooth coupé, veille/arrière-plan, reconnexion et fermeture. Contrôler le manifeste Android release fusionné pour confirmer l’absence de permission Internet. Capturer le trafic radio en laboratoire pour vérifier qu’aucun texte ni secret n’est transmis en clair.

Les tests de transport simulé vérifient le protocole applicatif, pas le comportement réel de CoreBluetooth, du chipset Android, de la caméra ni de la pile radio.
