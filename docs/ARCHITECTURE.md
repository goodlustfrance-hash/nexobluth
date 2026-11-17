# NexoBluth 2.2 — architecture et protocole

La 2.2 ajoute `voice/voice_note.dart` (capture et annulation), `voice/audio_playback.dart` (lecture locale), `voice/live_audio.dart` (PCM/Opus), `voice/live_crypto.dart` (contrôles et paquets authentifiés), `voice/live_controller.dart` (invitation et tours de parole), et `ui/voice_controls.dart`. Le protocole vocal et ses limites sont détaillés dans [VOIX.md](VOIX.md).

La v2.1 ajoute un gestionnaire séparé de pièces jointes directement entre contacts BLE. Le protocole des textes décrit ici reste compatible avec la v2 ; voir [FICHIERS.md](FICHIERS.md) pour le chiffrement, les formats de paquets, le consentement et la reprise des fichiers.

Cette version implémente un maillage applicatif opportuniste sur GATT BLE. Ce n’est pas le standard Bluetooth Mesh SIG. Les téléphones participent quand l’application est ouverte. Le routeur conserve une enveloppe entre deux rencontres sans connexion continue. LoRa passe par un boîtier Meshtastic extérieur.

## Arborescence et ordre de lecture

```text
lib/
  main.dart                   Lance MeshHome avec le thème NexoApp
  ble/mesh_network.dart       Central + périphérique simultanés ; voisinage ; radio
  core/framing.dart           Fragmentation BLE et réassemblage bornés
  core/invitation.dart        Générateur aléatoire sécurisé ; héritage v1
  mesh/mesh_link.dart         Interface de transport et types de voisins
  mesh/identity.dart          Identité Ed25519 / X25519, cartes publiques NX2
  mesh/envelope.dart          Chiffrement AES-GCM et signatures des enveloppes
  mesh/router.dart            Files persistantes, routage, reçus, expiration, budgets
  lora/meshtastic_wire.dart   Protobuf PhoneAPI, garde de configuration, trames LoRa
  storage/vault.dart          Coffre chiffré, clé native, transactions à deux fichiers
  files/attachment.dart      Manifeste et chiffrement AES-GCM par blocs
  files/blob_store.dart      Import en flux, fichiers chiffrés, vérification/export
  files/attachment_manager.dart  Consentement et transfert direct BLE avec reprise
  ui/attachment_card.dart    Réception, progression, pause, ouverture et export
  ui/mesh_home.dart           Contacts, conversations, réseau, Meshtastic, réglages
  ui/invitation_scanner.dart  Lecture QR locale ; mode carte NX2
  ui/nexo_app.dart            Thème Material et ancienne interface v1
android/                     Projet Kotlin ; permissions ; exclusions de sauvegarde
ios/                         Projet Swift ; Keychain ; dossier hors sauvegarde
test/                        Crypto, coffre, routage, codecs, interface
tool/                        Vérification et captures Flutter
```

Les anciens `ble_transport.dart`, `chat_link.dart`, `chat/`, `session_crypto.dart` et leurs tests documentent la v1. Ils ne sont pas lancés par `main.dart`. Les cartes NX2 et le service v2 sont incompatibles avec les invitations NXB1 et le protocole v1. L’ancienne architecture est dans `ARCHITECTURE_V1.md`.

```mermaid
flowchart TD
  UI[Interface Flutter] --> Router[MeshRouter : file et reçus]
  Router --> Vault[Coffre AES-GCM sur disque]
  Vault --> Keys[Keychain iOS / Keystore Android]
  Router --> Envelope[Enveloppes scellées et signées]
  Router --> Link[MeshLink]
  Link --> Network[MeshNetwork]
  Network --> Central[Central BLE : scan, connexions, écritures]
  Network --> Peripheral[Périphérique BLE : annonce, GATT, notifications]
  Network --> PhoneAPI[PhoneAPI Meshtastic via BLE]
  PhoneAPI --> LoRa[Boîtier et réseau radio LoRa]
```

## 1. Scan, annonce et connexions BLE

Démarrer initialise les deux gestionnaires natifs, demande les permissions puis publie le service. Le scan filtre NexoBluth et Meshtastic pendant 25 secondes par cycle de 40 secondes. Les candidats NexoBluth sont connectés automatiquement dans la limite de deux connexions sortantes ; trois abonnements entrants sont acceptés. Ces plafonds ne garantissent pas que le matériel dispose des ressources correspondantes.

| Objet | UUID / propriété |
|---|---|
| Service v2 | `6e65786f-626c-4274-9102-b2a092086501` |
| RX central → périphérique | `6e65786f-626c-4274-9102-b2a092086502`, write |
| TX périphérique → central | `6e65786f-626c-4274-9102-b2a092086503`, notify |

L’annonce expose uniquement le service ; le Hello applicatif transmet l’identifiant stable du nœud. Un Hello identique à soi ou un changement d’identité sur une connexion ferme cette connexion. Le Hello n’authentifie pas le relais. Deux connexions physiques réciproques peuvent exister ; le routeur déduplique par identifiant logique et par enveloppe.

Les écritures GATT `withResponse` sont sérialisées par connexion, avec timeouts. Le MTU utile est lu puis borné entre 20 et 180 octets. Un heartbeat toutes les 20 secondes abandonne les liens silencieux au-delà de 90 secondes. Les reconnexions sont espacées et les files bornées. Sur iOS, les abonnements aux notifications et le heartbeat remplacent l’événement de connexion serveur disponible uniquement sur Android dans ce plugin.

Une confirmation ATT concerne un fragment, pas la sauvegarde d’un message. Les confirmations applicatives interviennent après réassemblage, validation et commit.

Fragment BLE : magic `0x4e`, version 1, ID de paquet uint32, index uint16, nombre de fragments uint16, big-endian (10 octets). Réassemblage : quatre paquets incomplets maximum, 8 192 octets par paquet, 15 secondes sans progression et 120 secondes au total. Les doublons contradictoires sont rejetés. Le routeur applique ensuite ses limites plus petites.

## 2. Identité et chiffrement de bout en bout

Une installation génère deux graines aléatoires de 32 octets : signature Ed25519 et échange X25519. L’ID de contact est SHA-256 des deux clés publiques concaténées, tronqué à 16 octets. La carte `NX2-` contient ces clés publiques et un nom UTF-8 de 64 octets maximum en Base64URL, sans secret. Le nom est indicatif ; l’empreinte doit être comparée. Le destinataire accepte uniquement les expéditeurs explicitement ajoutés et non bloqués.

Pour chaque enveloppe, l’expéditeur génère une paire X25519 éphémère. Le secret partagé avec la clé publique statique du destinataire passe dans HKDF-SHA256, avec l’en-tête comme sel et le label `NexoBluth/sealed-envelope/v2`. AES-256-GCM chiffre le contenu, avec nonce aléatoire de 12 octets et en-tête en données authentifiées. Ed25519 signe en-tête, chiffré et tag. Les primitives viennent de `cryptography`.

Format v2, offsets à partir de zéro, entiers big-endian :

| Octets | Contenu |
|---|---|
| 0–3 | `NXB` puis version binaire 2 |
| 4 | Type 1 texte / 2 reçu |
| 5 | Maximum de sauts signé : émis à 6, accepté de 1 à 8 |
| 6–21 | Sel aléatoire de 16 octets |
| 22–25 / 26–29 | Création / expiration, secondes Unix |
| 30–61 | Clé publique de signature de l’expéditeur |
| 62–93 | Clé publique X25519 de l’expéditeur |
| 94–109 | ID du destinataire |
| 110–141 | Clé publique X25519 éphémère |
| 142–153 | Nonce AES-GCM |
| 154… | Chiffré, tag GCM 16 octets, signature 64 octets |

L’ID d’enveloppe est **SHA-256 de toute l’enveloppe signée, tronqué à 16 octets**. Il ne dépend pas uniquement d’un ID arbitraire choisi par l’expéditeur. Overhead : 234 octets. Texte : 1 à 1 024 octets UTF-8. Reçu : 16 octets portant l’ID original. Taille reçue maximale : 1 536 octets, puis contrôle du contenu. Une enveloppe expirée, trop future (> 5 minutes), de durée > 7 jours ou mal signée est rejetée.

Format spécifique **non audité**. L’éphémère de l’expéditeur n’apporte pas de forward secrecy contre une compromission ultérieure de la clé privée statique du destinataire. Pas de Double Ratchet, renouvellement automatique des contacts ou révocation distante. Les relais voient clés publiques, identifiants, dates, type et taille ; pas le texte clair.

## 3. Inventaires, demandes et confirmations

| Type BLE | Corps |
|---|---|
| 1 Hello | ID de nœud, 16 octets |
| 2 Offer | Jusqu’à 32 IDs d’enveloppes |
| 3 Want | Jusqu’à 8 IDs demandés |
| 4 Bundle | Sauts parcourus sur 1 octet, puis enveloppe signée |
| 5 Stored | IDs annoncés et déclarés stockés par le voisin |
| 6 / 7 | Ping / pong |

À chaque rencontre et toutes les 30 secondes, le routeur propose un inventaire tournant. Le voisin demande les IDs inconnus. L’émetteur envoie les enveloppes éligibles avec un saut supplémentaire. Un relais vérifie signature, TTL et quotas, sauvegarde l’enveloppe opaque puis émet Stored. Les événements sont sérialisés, limités à 48 en file et 180 par minute par voisin.

Le destinataire vérifie le contact, déchiffre puis sauvegarde **le message et son reçu** avant Stored. Le reçu est une nouvelle enveloppe signée et chiffrée à l’expéditeur, pouvant revenir par un autre chemin. L’expéditeur accepte seulement un reçu du destinataire attendu portant l’ID exact d’un message émis. Un ACK de relais ne suffit jamais.

Les reçus expirent après sept jours et consomment les quotas. Le message peut avoir été reçu sans que le reçu revienne : la confirmation reste alors inconnue. Il n’y a pas de confirmation de lecture humaine.

## 4. Conservation et transport différé

```mermaid
sequenceDiagram
  participant A as Expéditeur A
  participant B as Relais B
  participant C as Destinataire C
  A->>A: Chiffrer et sauvegarder
  A->>B: Enveloppe chiffrée
  B->>B: Vérifier et sauvegarder
  B-->>A: Copie stockée
  Note over B: Déconnexion, déplacement, redémarrage
  B->>C: Enveloppe conservée
  C->>C: Déchiffrer, sauvegarder et créer le reçu
  C-->>B: Reçu scellé pour A
  Note over B: Nouvelle rencontre avec A
  B-->>A: Reçu signé de C
  A->>A: Marquer reçu ; retirer l’envoi de sa file
```

Le coffre persiste identité, contacts, historique, enveloppes, déduplication, budgets et préférences. Deux fichiers alternés contiennent du JSON entièrement chiffré AES-GCM avec nonce neuf et génération authentifiée. Écrire un temporaire, flusher puis renommer conserve l’autre instantané. Le démarrage charge la génération valide la plus récente ; si aucune n’est lisible, l’app refuse de remplacer les données. Une clé native absente avec coffre existant ne déclenche pas de régénération destructive.

Un échec de commit bloque les opérations jusqu’au redémarrage. Aucune confirmation de dépôt n’est alors émise, y compris sur rejeu. La récupération de l’ancien instantané après corruption reste une récupération d’urgence, pas une garantie contre destruction du disque ou rollback volontaire. La suppression d’un message est logique, sans garantie d’effacement forensique des anciens blocs.

Le JSON d’un instantané est limité à 3 Mio avant chiffrement. Plafonds : 128 contacts, 1 000 messages, 128 enveloppes (dont au plus 96 d’autrui, pour réserver de la place au trafic local), 4 096 IDs de déduplication, sept jours maximum. Les propres enveloppes sont copiables vers 32 voisins ; celles relayées vers 8 ; LoRa a un budget séparé de trois tentatives. Les copies BLE confirmées sont mémorisées. Désactiver le relais retire les enveloppes d’autrui. Arrêter un envoi retire seulement la copie locale. Nettoyer l’historique retire aussi les reçus associés aux messages entrants effacés, après avertissement explicite ; un expéditeur peut alors rester sans confirmation. Les messages sortants en attente sont conservés.

Le compteur de sauts parcourus n’est pas une preuve cryptographique du chemin. Les identifiants de voisinage sont déclaratifs. Un relais hostile peut changer d’ID, falsifier les sauts ou conserver des paquets ; les plafonds locaux et signatures ne constituent pas une résistance Sybil complète. Un graphe de connexions limité ne garantit pas que toutes les composantes d’une foule se joignent.

## 5. Extension Meshtastic

Le Bundle passe sur PRIVATE_APP 256, fragmenté en petites trames LoRa puis réassemblé avant le routeur. Les radios relaient selon leur firmware ; les relais téléphoniques peuvent poursuivre en BLE ou différé. Les sauts Meshtastic et NexoBluth sont distincts.

Pas d’inventaires BLE diffusés en LoRa. Au plus une enveloppe par minute, trois tentatives espacées de cinq minutes par enveloppe et cinq secondes entre fragments. Tentatives et prochain créneau sont sauvegardés avant émission. Une écriture acceptée au boîtier donne « Transmis au boîtier », pas une preuve radio ; seul le reçu E2EE confirme la livraison. Voir `MESHTASTIC.md` pour les UUID, champs et essais matériels.

## 6. Interface et cycle de vie

`MeshHome` ouvre le coffre et le routeur. Les API BLE natives ne sont appelées qu’au bouton Démarrer. `MeshConversation` appelle le routeur, sans manipuler caractéristiques GATT ou clés privées.

L’arrière-plan arrête les connexions ; la file reste sur disque. Au retour, la recherche repart si demandée ; le boîtier doit être reconnecté dans Réseau. Pas de garantie de relais sur iPhone endormi. Une dorsale permanente nécessite des relais matériels alimentés et testés.
