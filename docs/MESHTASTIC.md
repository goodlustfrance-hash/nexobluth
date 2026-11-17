# Extension Meshtastic / LoRa

Choix retenu : Meshtastic. Aucun matériel n’est encore disponible dans cette session. L’adaptateur BLE et ses tests de protocole sont implémentés ; **aucune combinaison boîtier / firmware n’est déclarée validée en conditions réelles**. Le chat BLE fonctionne indépendamment de cette extension.

## Matériel et préparation

Prévoir deux nœuds Meshtastic dotés de BLE et de LoRa, leurs antennes adaptées et une alimentation. Un nœud relié à chaque téléphone suffit pour un premier essai. Des nœuds intermédiaires peuvent étendre le réseau selon terrain et firmware. Une puce LoRa n’est pas intégrée par cette application au téléphone.

1. Choisir la variante de fréquence adaptée au pays d’utilisation et aux règles locales ; ne pas choisir automatiquement une région d’après la langue du téléphone. Consulter les [régions officielles](https://meshtastic.org/docs/configuration/radio/lora/) et vérifier les exigences locales avant d’émettre.
2. Installer un firmware Meshtastic compatible, puis configurer les radios avec l’application officielle. Relever modèle, firmware, région, paramètres LoRa et canal pour le rapport d’essai.
3. Utiliser les mêmes paramètres radio et le même canal sur les deux boîtiers. Un canal privé avec clé aléatoire dédiée limite les participants radio ; le chiffrement NexoBluth reste indépendant de cette clé de canal.
4. Désactiver MQTT local ainsi que `uplink_enabled` et `downlink_enabled` du canal choisi. Fermer l’application Meshtastic pour libérer le lien BLE du boîtier.
5. Échanger et vérifier les cartes publiques NexoBluth entre téléphones. Démarrer le réseau, ouvrir Réseau, choisir l’index du canal de 0 à 7 puis connecter le boîtier détecté. Accepter l’éventuel appairage BLE demandé par l’OS.
6. Attendre « Meshtastic connecté ». Activer **Autoriser les envois LoRa**. Les nouveaux textes sont limités à 160 octets UTF-8, donc moins de 160 caractères pour certains alphabets ou emoji.
7. Envoyer un texte court puis attendre le reçu du destinataire. Garder les deux applications ouvertes. Aucune livraison n’est garantie quand les boîtiers ne se joignent pas.

Les messages BLE plus anciens ne sont pas tronqués : les enveloppes > 600 octets restent transportables par BLE mais ne partent pas en LoRa. Le canal de l’interface doit correspondre à celui configuré sur les boîtiers.

## Intégration PhoneAPI

Sources : [documentation officielle PhoneAPI](https://github.com/meshtastic/meshtastic-sdk/blob/main/docs/protocol.md) et [définitions protobuf officielles](https://github.com/meshtastic/protobufs/tree/master/meshtastic), consultées le 16 novembre 2026. Le codec borné encode les champs nécessaires et ignore les champs inconnus compatibles. Il n’intègre pas toute l’administration Meshtastic et ne modifie pas la configuration.

| Élément | UUID |
|---|---|
| Service BLE | `6ba1b218-15a8-461f-9fa8-5dcae273eafd` |
| FromRadio, lecture FIFO | `2c55e69e-4993-11ed-b878-0242ac120002` |
| ToRadio, écriture avec réponse | `f75c76d2-129e-4dad-a1dd-7866124401e7` |
| FromNum, notification de disponibilité | `ed9da18c-a800-4f66-a670-aa7547e34453` |

FromNum déclenche la vidange de FromRadio jusqu’à une lecture vide. Un polling toutes les deux secondes complète ce mécanisme. Le client envoie `ToRadio.want_config_id` (champ 3), nonce aléatoire non nul, et attend `FromRadio.config_complete_id` (champ 7) correspondant. Il relève MyNodeInfo (champ 3), ModuleConfig (champ 9, mqtt sous-champ 1) et Channel (champ 10). Sans observation explicite de MQTT désactivé et d’un canal actif sans pont, il refuse de devenir prêt. Les messages lus avant la fin de configuration sont tamponnés de manière bornée, puis transmis au routeur après validation.

Émission : `ToRadio.packet` champ 1 ; MeshPacket.to fixed32 champ 2 = broadcast, channel champ 3, decoded champ 4, id fixed32 champ 6, hop_limit champ 9 = 3. Data.portnum champ 1 = **PRIVATE_APP 256**, payload champ 2, bitfield champ 9 explicitement zéro (pas de consentement MQTT). Écritures `withResponse`. MTU utile requis : 240 octets minimum ; Android demande 517, iOS négocie via CoreBluetooth.

Réception : `FromRadio.packet` champ 2. Les paquets marqués `via_mqtt`, d’un autre canal, d’un autre port ou provenant du nœud local sont écartés. Trame NexoBluth : `NXL` puis version binaire 2. En-tête 14 octets : magic/version 4, ID aléatoire 8, index 1, nombre 1. Charge utile ≤ 180 octets ; jusqu’à quatre fragments et 602 octets réassemblés. Réassemblage par source radio et ID, 16 assemblages simultanés, expiration dix minutes.

## Débit, indépendance et limites

- L’émission Meshtastic est un broadcast ; l’enveloppe E2EE vise un seul contact. Les clients Meshtastic ordinaires ne l’affichent pas comme un texte, et Bitchat ne la déchiffre pas.
- L’overhead est significatif : 160 octets de texte donnent une enveloppe de 394 octets, donc trois trames ; un reçu donne généralement deux trames. Perdre un fragment retarde toute l’enveloppe.
- Les budgets de l’app ne constituent pas un calcul d’airtime ou une autorisation réglementaire. Région, firmware, modem, duty cycle et occupation du canal restent déterminants. L’app ne règle ni puissance, ni fréquence, ni rôle radio.
- « Transmis au boîtier » signifie seulement que ses écritures BLE ont été acceptées. Les erreurs firmware, files radio pleines et pertes ne sont jamais annoncées comme une livraison finale. Pas de retransmission infinie.
- La vérification MQTT porte sur **le boîtier local** et le canal choisi. L’app ne peut pas empêcher un tiers de recopier le trafic ou d’utiliser un pont distant. Un réseau exclusivement radio doit être constitué et vérifié comme tel.
- Si un firmware ne fournit pas le module MQTT ou les champs attendus, la garde refuse la connexion ; une adaptation testée sera nécessaire. Aucun contournement silencieux.
- Les six sauts téléphoniques NexoBluth s’ajoutent aux sauts Meshtastic ; ils ne mesurent pas une distance ou le nombre total de radios.

## Premier essai matériel

1. Valider BLE direct et coffre sur chaque OS sans LoRa.
2. Consigner modèles, firmware et paramètres. Vérifier d’abord un texte entre boîtiers avec l’app officielle, puis la fermer.
3. Placer les téléphones hors portée BLE directe, boîtiers toujours joignables. Mode avion avec Bluetooth réactivé, aucun accès Internet/MQTT.
4. Vérifier texte et reçu dans les deux sens. Un relais NexoBluth ne doit pas afficher le texte clair dans ses conversations.
5. Couper un boîtier au milieu d’un envoi : vérifier statut non livré, file persistante et reprise bornée. Répéter après redémarrage du téléphone.
6. Réactiver MQTT puis reconnecter : la garde doit refuser. Répéter avec uplink/downlink, mauvais canal et MTU insuffisant.
7. Mesurer pertes, latence, fragments, occupation et autonomie avant diffusion. Consigner les résultats dans `VALIDATION.md`, sans déduire une portée universelle d’un seul essai.
