# NexoBluth — communiquer loin sans Internet

Étude technique au 16 novembre 2026. Le dossier décrit les principales familles de solutions et une architecture proposée. Mise à jour : la version 2 implémente maintenant le maillage BLE, le stockage différé et un adaptateur Meshtastic expérimental. Les autres transports restent une étude. Consulter ARCHITECTURE.md et MESHTASTIC.md pour le périmètre réel ; les essais physiques restent à effectuer.

## La condition physique indispensable

Une application ne peut pas créer une liaison entre deux points sans support de transmission. « Sans Internet et sans opérateur mobile » est possible. « Sans aucun réseau, relais, satellite, câble ou déplacement physique » ne permet pas de transmettre à l’autre bout du monde. Un maillage Bluetooth constitue lui-même un réseau, construit par ses participants.

Deux cas existent : soit une chaîne de liaisons relie les personnes au même moment, soit des appareils transportent des messages chiffrés dans le temps jusqu’à rencontrer d’autres relais. Une application ne peut pas garantir une livraison quand aucun de ces chemins n’existe. Le second cas correspond aux réseaux tolérants aux délais et aux interruptions décrits dans [la RFC 9171](https://www.rfc-editor.org/rfc/rfc9171.html).

## Ce que fait Bitchat

Bitchat distingue un maillage BLE local et le transport mondial Nostr sur Internet. Son architecture décrit la découverte, le relais multi-saut et des messages privés chiffrés. Cela ne signifie pas que le Bluetooth traverse les continents. Son document de protocole décrit aussi des mécanismes de stockage/relais différé. Sources : [README officiel](https://github.com/permissionlesstech/bitchat/blob/main/README.md), [whitepaper](https://github.com/permissionlesstech/bitchat/blob/main/WHITEPAPER.md).

Pour reprendre son interopérabilité, il faudrait respecter exactement son protocole réseau, son format d’enveloppes et ses échanges cryptographiques. Une application Flutter utilisant seulement BLE et AES n’est pas automatiquement compatible. La variante Android dispose de son [propre dépôt officiel](https://github.com/permissionlesstech/bitchat-android).

## Comparaison des solutions

Les portées ne sont pas des garanties : antennes, obstacles, hauteur, puissance, météo selon la bande et disponibilité des participants modifient les résultats. Un record radio en visibilité directe ne représente pas l’usage en ville.

| Solution | Sans Internet pendant l’échange ? | Matériel / infrastructure | Ce qu’elle permet réellement | Limite décisive |
|---|---|---|---|---|
| BLE direct | Oui | Deux téléphones compatibles | Conversation de proximité | Portée radio locale ; restrictions des OS |
| Maillage BLE applicatif | Oui | Téléphones relais équipés de l’application | Étendre une zone par sauts | Chaque saut exige un relais disponible ; aucun franchissement automatique des zones vides |
| Wi-Fi local / hotspot sans accès Internet | Oui | Téléphones et éventuellement routeur local | Plus de débit pour fichiers, images ou voix locale | Le Wi-Fi est local ; il ne crée pas de couverture mondiale |
| Wi-Fi Aware / Nearby Connections | Oui pour le transport local | Téléphones compatibles et intégrations natives | Découverte P2P, débit supérieur au BLE | Compatibilité matérielle/OS et permissions à vérifier |
| Faisceaux Wi-Fi directionnels / réseau communautaire | Oui | Antennes, relais alimentés et sites en visibilité | Relier des bâtiments ou segments régionaux | Déploiement physique, terrain et entretien ; pas une simple mise à jour d’app |
| LoRa avec Meshtastic | Oui si tous les sauts sont radio | Radios LoRa reliées aux téléphones | Textes courts sur des distances de plusieurs kilomètres selon conditions | Faible débit, airtime limité, couverture dépendante des nœuds |
| LoRa avec MeshCore | Oui si chemin entièrement radio | Radios et répéteurs compatibles | Routage multi-saut sur réseau indépendant | Firmware/protocole distinct de Meshtastic ; besoin de relais |
| Reticulum + RNode / autres interfaces | Oui si interfaces choisies hors Internet | Radios, passerelles et nœuds de transport | Assembler plusieurs supports dans un réseau autonome | Une pile réseau ne remplace pas les liaisons manquantes |
| Radio VHF/UHF et répéteurs | Oui | Émetteurs, modems, antennes et stations | Couverture régionale selon implantation | Matériel spécialisé et cadre d’exploitation à valider |
| Radio HF / ondes courtes | Oui, suivant la chaîne choisie | Radios HF, modems, antennes, alimentation | Liaisons très longues distances selon propagation | Débit réduit, propagation variable ; contraintes réglementaires et de confidentialité à étudier |
| Satellite dédié, par exemple Iridium SBD | Pas de Wi-Fi/4G requis au terminal | Modem/antenne satellite, service opérateur, intégration fournisseur | Couverture internationale avec messages courts | Réseau externe, abonnement et souvent passerelle/serveur ; pas conforme à « zéro réseau, zéro serveur » |
| Satellite intégré à certains téléphones | Sans couverture mobile terrestre dans les zones prises en charge | Téléphone, OS et service compatibles | Fonctions prévues par l’opérateur et le fabricant | Aucun accès universel garanti pour une app Flutter ; disponibilité pays/modèles et API à vérifier |
| Stockage puis transport physique (DTN) | Oui | Téléphones, véhicules ou supports de stockage en déplacement | Messages transportables entre régions et continents | Délai non borné, livraison non garantie, pas de conversation instantanée |
| Passerelle Internet volontaire / Nostr | Le téléphone local peut être hors ligne ; le chemin global utilise Internet | Au moins une passerelle connectée de chaque côté ou accès ultérieur | Portée mondiale plus pratique | Ne respecte pas une interdiction d’Internet sur tout le parcours |

Les technologies câblées, optiques et acoustiques sont d’autres supports physiques possibles. Elles demandent elles aussi une chaîne continue ou des relais : elles n’ajoutent aucune capacité mondiale à un téléphone isolé. QR, NFC ou câble USB sont surtout utiles pour transmettre une invitation ou des enveloppes lors d’un contact local. GPS/GNSS fournit une position ; ce n’est pas un émetteur de messages vers un contact. Blockchain, IA, VPN ou « décentralisation » n’ajoutent pas de portée radio.

Références des mécanismes locaux : [Nearby Connections](https://developers.google.com/nearby/connections/overview), [Wi-Fi Aware Android](https://developer.android.com/develop/connectivity/wifi/wifi-aware), [API Wi-Fi Apple](https://developer.apple.com/documentation/technotes/tn3111-ios-wifi-api-overview). Apple documente Wi-Fi Aware à partir d’iOS 26 sur les matériels compatibles, ouvrant une piste d’interopérabilité avec les équipements non Apple. Il faut un essai Android/iOS concret avant d’en faire une promesse produit. Apple conseille aussi la migration de Multipeer Connectivity vers [Network framework](https://developer.apple.com/documentation/technotes/tn3213-moving-from-multipeer-connectivity-to-network-framework).

Références radio : [Meshtastic](https://meshtastic.org/docs/introduction/), [MeshCore](https://github.com/meshcore-dev/MeshCore), [interfaces Reticulum](https://reticulum.network/manual/interfaces.html), [matériel et liaisons de transport Reticulum](https://reticulum.network/manual/hardware.html). Meshtastic, MeshCore et Reticulum sont des choix de protocoles distincts, pas des réseaux automatiquement interopérables. Un pont doit convertir le transport tout en préservant le chiffrement de bout en bout de NexoBluth. LoRa brut peut fonctionner sans infrastructure LoRaWAN ; il ne faut pas confondre ces deux architectures.

Références satellite : [Iridium SBD](https://www.iridium.com/services/iridium-short-burst-data-sbd), [module Iridium 9603](https://www.iridium.com/products/iridium-9603-module), [Messages via satellite Apple](https://support.apple.com/en-ie/120930). Iridium décrit un service de paquets entre les équipements et des systèmes hôtes ; une intégration exige de préciser le chemin de bout en bout avec le fournisseur. La présence de Messages via satellite dans iOS ne prouve pas l’existence d’une API satellite libre pour NexoBluth. Aucune disponibilité au Maroc ni intégration tierce universelle n’est supposée ici.

## Recommandation pour NexoBluth

La radio HF peut exploiter la propagation ionosphérique sur de longues distances, mais cette propagation varie et peut être interrompue par la météo spatiale : [NOAA, communications HF](https://www.spaceweather.gov/impacts/hf-radio-communications). Des modems logiciels tels que [FreeDATA](https://github.com/DJ2LS/FreeDATA) transportent fichiers et messages sur radio HF. Cela reste une piste d’ingénierie spécialisée, pas une permission d’émettre un chat chiffré sur n’importe quelle bande : l’usage et les règles applicables doivent être validés dans les pays concernés.

Je recommande un produit **local d’abord, extensible par transports**, avec trois offres clairement différenciées :

1. **Téléphone seul** : découverte BLE, messages privés, salons, QR de contacts, relais entre utilisateurs consentants et file d’attente différée. Fonctionne localement sans opérateur ; aucune promesse mondiale.
2. **Radio longue portée** : téléphone en BLE vers un petit boîtier LoRa, puis réseau de relais radios indépendants. Choisir d’abord un écosystème (Meshtastic, MeshCore ou Reticulum/RNode) après essais. Les relais fixes alimentés sont plus adaptés à une dorsale que des applications iOS susceptibles d’être suspendues.
3. **Transport interrégional** : courriers DTN si l’indépendance est prioritaire et le délai acceptable ; satellite si une liaison internationale plus rapide justifie matériel et abonnement. Une passerelle Internet serait une option séparée, explicitement désactivable, si cette contrainte change.

Pour une personne à Casablanca et une autre à Paris : deux téléphones seuls ne suffisent pas. Il faut soit une succession effective de relais, soit un transporteur qui emporte l’enveloppe chiffrée, soit un service satellite, soit une liaison Internet acceptée. Le logiciel peut sélectionner un chemin disponible ; il ne peut pas inventer le chemin.

## Architecture cible du produit étendu — à développer

```mermaid
flowchart TD
    App[Application Flutter : contacts, groupes, statut réel] --> Crypto[Identités vérifiées et enveloppes E2EE]
    Crypto --> Queue[File persistante chiffrée et expirations]
    Queue --> Router[Routeur : coûts, énergie, débit, consentement]
    Router --> BLE[Adaptateur BLE et maillage local]
    Router --> WiFi[Adaptateur Wi-Fi local / Aware]
    Router --> Radio[Adaptateur boîtier LoRa / Reticulum]
    Router --> Courier[Export et relais différés DTN]
    Router --> Satellite[Passerelle satellite optionnelle]
    Router -. option explicite .-> Internet[Passerelle Internet / Nostr]
```

Le routeur doit connaître les capacités de chaque transport : taille utile maximale, voisin atteignable, coût, délai, énergie et caractère hors Internet. L’utilisateur peut imposer `offlineStrict` ; un chemin incluant un segment Internet est alors interdit. Si le relais ne fournit pas une preuve vérifiable de son chemin, afficher « chemin inconnu » plutôt que certifier un trajet intégralement hors Internet. Une simple étiquette déclarée par un relais n’est pas une preuve.

Séparer la **confidentialité du destinataire** du **chiffrement de liaison**. Une enveloppe pour Alice doit rester illisible pour Bob quand Bob la relaie, même si Bob a sa propre liaison sécurisée avec l’expéditeur. La clé prépartagée de la v1 n’était adaptée qu’à la conversation directe à deux ; la v2 emploie des enveloppes scellées au destinataire, décrites dans ARCHITECTURE.md.

Le moteur de relais doit intégrer : identifiant unique de message, destinataire, expiration, limite de sauts, déduplication bornée, plafond d’espace et d’airtime, débit limité par voisin, budget de copies et preuve de réception de bout en bout. Un ACK de relais signifie « stocké chez un intermédiaire », jamais « reçu par le destinataire ». Des limites locales restent nécessaires contre les relais qui falsifient le nombre de sauts ou recopient les paquets.

Cible de sécurité pour les évolutions du maillage : protocole d’échange authentifié éprouvé avec clés éphémères, clés de contacts vérifiées par QR/empreinte, chiffrement authentifié des enveloppes et gestion explicite des clés de groupe. AES-256-GCM peut rester la primitive de contenu ; il ne résout pas à lui seul l’identité, la rotation des clés ou les groupes. Avant usage sensible, audit du protocole et des implémentations natives.

## Ce qui rendrait le produit plus complet

Ces points sont des objectifs de produit, pas une affirmation de supériorité sur toutes les versions de Bitchat :

- État visible : « en attente d’un relais », « confié à un relais », « reçu », « expiré », « chemin inconnu ».
- Choix explicite du mode strictement hors Internet, du budget batterie et du stockage de relais.
- Texte prioritaire sur les radios lentes ; notes vocales compressées et fichiers seulement sur transports adaptés.
- Groupes privés avec rotation des clés à l’arrivée et au départ d’un membre.
- Interface français/arabe, accessibilité et indication d’absence réelle de route.
- Historique local chiffré optionnel ; mode éphémère conservé.
- Blocage et consentement au relais, quotas contre le spam, pas de coordonnées GPS exposées par défaut.
- Relais fixes de quartier et diagnostics de terrain : accusés de réception, latence et énergie réellement mesurés.

## Étapes de réalisation et critères de validation

| Lot | Livrable | Critère de passage |
|---|---|---|
| A — présent dans ce dossier | Source Flutter du chat BLE à deux, QR, AES-GCM, tests | Analyse et tests locaux, puis validation radio sur quatre combinaisons Android/iOS |
| B — maillage local | Identités, découverte multi-voisins, enveloppes E2EE, relais et groupes | A→B→C fonctionne quand A et C sont hors de portée ; B ne peut pas déchiffrer ; boucles et doublons maîtrisés |
| C — différé | Stockage chiffré, expirations, budget de copies, reprise après redémarrage | A donne une enveloppe à B ; B rencontre C plus tard ; ACK final et suppression cohérents |
| D — radio | Adaptateur d’un écosystème LoRa et boîtiers compatibles | Deux téléphones hors de portée BLE échangent via deux radios, sans route Internet |
| E — dorsale | Reticulum/radios et relais fixes ou service satellite choisi | Démonstration sur les sites réels avec parcours documenté, coûts et délais mesurés |
| F — diffusion publique | Audit, builds signés et tests énergie/interoperabilité | Matrice matérielle vérifiée ; limites de service expliquées sans promesse de livraison impossible |

État v2 : B est implémenté pour les conversations individuelles (groupes absents), C est implémenté avec tests en mémoire et sur fichiers, D possède un adaptateur Meshtastic avec tests de codec mais attend les essais matériels. E et F restent à réaliser. Une alternative est d’étudier une reprise des moteurs natifs Bitchat Swift/Kotlin, avec licence et protocole vérifiés, puis d’exposer leurs capacités à Flutter. Cela peut réduire la réécriture d’un moteur maillé, mais ne supprime ni les essais, ni les limites des OS, ni la nécessité d’une liaison physique mondiale.
