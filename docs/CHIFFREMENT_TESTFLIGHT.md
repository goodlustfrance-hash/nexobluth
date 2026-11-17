# Dossier de chiffrement NexoBluth 2.2.0 (8)

Préparation du 17 novembre 2026. Périmètre actualisé par le propriétaire : **Maroc et États-Unis uniquement pour la première bêta ; France reportée**. Ce document rassemble les faits techniques et les prochaines démarches ; il ne constitue ni une attestation signée, ni un récépissé ANSSI, ni un classement américain CCATS, ni une autorisation marocaine.

Le propriétaire confirme ne disposer d’aucun document de conformité pour NexoBluth. Il a refusé de créer un compte ANSSI et précisé ne pas résider en France. La démarche française est laissée de côté conformément à sa décision de reporter les tests en France. Aucune démarche authentifiée ANSSI n’a été créée ou déposée ; ne pas lui redemander cette connexion sans nouveau choix de sa part.

## Situation Apple vérifiée

Le build iOS est techniquement valide dans TestFlight. L’état « Informations manquantes » correspond à la déclaration de chiffrement. Dans **Gérer**, le parcours des algorithmes standard hors chiffrement Apple, suivi de **France : Oui**, impose une pièce justificative. Dans **Informations sur l’app → Documents sur le chiffrement des apps → Charger**, Apple demande successivement l’objectif de l’app, le type d’algorithmes et la distribution en France.

À l’étape 3, le document explicitement demandé est le **formulaire français de déclaration et demande d’autorisation d’opérations relatives à un moyen de cryptologie**. Le bouton Enregistrer reste désactivé tant qu’aucune pièce n’est jointe. Aucune déclaration définitive n’a été soumise, aucun fichier non officiel n’a été présenté comme récépissé et aucun code d’exemption n’a été ajouté à l’IPA.

Le choix « standard » a servi à préparer le parcours correspondant aux primitives effectivement présentes. **Il ne tranche pas la classification réglementaire du protocole propre à NexoBluth.** Cette qualification doit être vérifiée avant le dépôt définitif ; elle peut modifier les documents américains à joindre.

Le retrait de la France permet de préparer une réponse **France : Non** pour ce périmètre de bêta. Il ne détermine pas la catégorie de chiffrement. L’aperçu officiel Apple inclut les protocoles cryptographiques non publiés dans sa définition du chiffrement non standard. Le build reste `MISSING_EXPORT_COMPLIANCE` : aucune exemption n’a été soumise. Après autorisation explicite du propriétaire, la question détaillée conservée dans `artifacts/NexoBluth-question-Apple-chiffrement.txt` a été **envoyée le 17 novembre 2026 à Apple Developer Support, App Setup → Encryption**. Le numéro de dossier reçu est conservé dans les artefacts locaux ; aucune clé, source privée ou conversation n’a été jointe. Une réponse Apple sur son questionnaire ne remplace pas une éventuelle détermination BIS ou DGSSI.

Le propriétaire a précisé être **le seul testeur envisagé actuellement** et ne toujours disposer que de ses Android Samsung/Honor, sans iPhone. Le groupe interne **NexoBluth - Test personnel** est créé, sans distribution automatique, avec zéro testeur et zéro build associé tant que la conformité reste en attente. Aucun groupe externe ni lien public n’a été créé. Toute future phase externe reste limitée aux destinations confirmées Maroc / États-Unis ; le nom d’un groupe TestFlight ne crée pas de restriction géographique.

Les descriptions françaises et anglaises, l’adresse de retour, les consignes du build et les notes de revue sont **enregistrées chez Apple** ; copie non secrète dans `artifacts/NexoBluth-TestFlight-beta-preparation.json`. Le propriétaire a confirmé le contact ABDELKRIM RTAIMATE / contact@software4u.cloud et fourni son téléphone, enregistré uniquement dans les coordonnées de revue Apple, sans le recopier dans le dépôt ni dans les archives sources. Contrôle API du 17 novembre à 13:04 UTC : les deux langues, les consignes, le contact et le téléphone sont présents ; les états interne et externe restent `MISSING_EXPORT_COMPLIANCE`.

## Texte de présentation préparé pour Apple

261 caractères, dans la limite de 300 affichée par le formulaire :

> NexoBluth permet d’échanger hors Internet des textes, fichiers, vocaux et de l’audio en direct via Bluetooth. Les contenus sont chiffrés de bout en bout. Les textes peuvent être relayés entre appareils ou via un boîtier Meshtastic/LoRa. Aucun compte ni serveur.

## Réponses techniques à reporter dans le formulaire ANSSI

| Champ | Valeur préparée |
| --- | --- |
| Nature du moyen | Logiciel, application mobile Android / iOS |
| Marque et dénomination du produit | NexoBluth |
| Version décrite | 2.2.0, build iOS 8 |
| Référence | Bundle ID `com.nexobluth.nexobluth`, SKU `NEXOBLUTH-IOS` |
| Fonction principale | Communications interpersonnelles privées : textes, fichiers et audio sur des liaisons radio locales |
| Description générale | Messagerie sans serveur applicatif, échanges Bluetooth LE, relais différés de textes et extension matérielle Meshtastic/LoRa pour les textes |
| Fonctions cryptographiques | Confidentialité des contenus transmis et stockés, authentification, intégrité, signatures applicatives |
| Protocoles | Formats propres au projet : enveloppes NexoBluth v2, fichiers v1, audio direct v1 ; Bluetooth LE/GATT ; PhoneAPI Meshtastic pour l’extension |
| AES | AES-256 en mode GCM, nonce 96 bits, tag 128 bits ; données, fichiers, audio, coffre |
| X25519 | Accord de secret sur Curve25519, représentations de clés sur 32 octets |
| Ed25519 | Signature des enveloppes ; graines et clés publiques de 32 octets, signatures de 64 octets |
| HKDF | HKDF-SHA256, dérivation de clés de 32 octets, séparées par contexte et usage |
| HMAC | HMAC-SHA256 pour les contrôles, clés et résultats de 32 octets |
| Hachage | SHA-256 pour les empreintes ; identifiants de contacts/enveloppes tronqués à 16 octets |
| Bibliothèque applicative | `cryptography` 2.9.0 ; stockage de clés natif via `flutter_secure_storage` 11.2.0 |
| Prétraitement | Texte UTF-8 ; vocaux AAC/M4A ; audio direct Opus ; blocs de fichiers de 4 096 octets maximum |
| Post-traitement | Encapsulation et fragmentation radio ; vérification avant déchiffrement/réassemblage |

La taille d’une graine X25519/Ed25519 ne doit pas être présentée comme une sécurité symétrique de 256 bits. Le détail des clés, nonces, en-têtes et limites est dans la brochure technique générée à partir du code.

Le formulaire vierge officiel a été téléchargé et lu le 17 novembre 2026 : sept pages, sans champ PDF interactif. Dans les choix proposés, la catégorie fonctionnelle à préparer est **Envoi, stockage, réception d’informations**. Pour les protocoles, choisir **Autre(s)** puis décrire les protocoles NexoBluth ; la voix sur Bluetooth n’est pas une implémentation SIP/RTP. La variante iOS décrite est un **logiciel** ; l’accessoire radio LoRa n’est pas inclus dans le binaire déclaré. Les fonctions cryptographiques proposées correspondent à **Authentification, Intégrité, Confidentialité et Signature**.

Ne pas inventer de SIRET pour une société étrangère. La dénomination et l’identité du compte Apple ne prouvent pas les coordonnées légales, l’habilitation du signataire ou la qualité de fabricant. La date de chargement de l’IPA n’est pas une date de mise sur le marché à recopier automatiquement.

## Documents préparés localement

- `output/pdf/NexoBluth-2.2.0-brochure-produit.pdf` : présentation du produit, une page.
- `output/pdf/NexoBluth-2.2.0-brochure-technique-chiffrement.pdf` : fonctions cryptographiques, trois pages.
- `tool/build_crypto_documents.py` : générateur reproductible avec ReportLab ; les quatre pages ont été rendues et inspectées.

Ces brochures sont des pièces préparatoires. Elles ne remplacent pas le formulaire et l’attestation de bonne foi signée du déclarant, ni les documents délivrés par une administration. Elles ne contiennent aucune clé privée ou donnée de conversation. Les dossiers `output`, `tmp` et `artifacts` sont exclus des sources distribuées ; conserver les documents administratifs personnels hors du dépôt.

## France : procédure conservée pour une phase ultérieure

La démarche ANSSI est disponible sur [demarche.numerique.gouv.fr](https://demarche.numerique.gouv.fr/commencer/declaration-relative-a-un-moyen-de-cryptologie). La notice datée du 31 mars 2026 décrit le formulaire en ligne et distingue l’accusé de dépôt de l’attestation de déclaration délivrée après acceptation.

Le [formulaire vierge officiel](https://demarche.numerique.gouv.fr/commencer/declaration-relative-a-un-moyen-de-cryptologie/dossier_vide) est conservé dans `artifacts/conformite/ANSSI-formulaire-vierge-officiel.pdf` pour préparer la saisie. Cette copie vierge ne constitue pas un dossier enregistré et ne doit pas être téléversée chez Apple comme preuve d’une déclaration accomplie.

Les brochures produit et technique sont prêtes. Il reste à confirmer le bénéficiaire/fabricant, ses coordonnées officielles, la personne responsable et la date de mise sur le marché. Pour une première déclaration d’une société étrangère, préparer le document d’immatriculation équivalent au Kbis et une présentation de la société. Le modèle d’attestation à compléter et signer se télécharge dans le formulaire officiel ; ne pas en inventer un document officiel de remplacement.

Le compte éditeur Apple est **Software4u LLC**. Cela ne suffit pas à établir son adresse légale, son numéro d’immatriculation, le pays d’origine du moyen ou l’habilitation du signataire : ces informations doivent provenir du propriétaire et de ses pièces officielles. Aucun dépôt ANSSI ni signature n’a été effectué.

Après déclaration, conserver le formulaire déposé et les documents ANSSI, puis joindre à Apple les justificatifs pertinents demandés. L’examen Apple et l’instruction ANSSI sont distincts ; aucune disponibilité immédiate de TestFlight n’est promise.

## États-Unis : point de classification à examiner

Les primitives AES-GCM, X25519, Ed25519 et HKDF sont publiées. En revanche, les formats d’enveloppes et de négociation NexoBluth sont propres au projet et le dépôt des sources est privé. Le BIS inclut certains protocoles propriétaires ou non publiés dans sa définition de « non-standard cryptography ». **Il n’est donc pas établi que NexoBluth relève d’une simple auto-classification.** Faire confirmer l’ECCN, l’éligibilité ENC et l’éventuel besoin de CCATS par le BIS ou un spécialiste export, avec la brochure technique. Ne pas déclarer arbitrairement un numéro CCATS, une exemption ou la catégorie 5D992.c.

Question technique préparée, non envoyée :

> NexoBluth 2.2.0 is a consumer offline messaging application using published AES-256-GCM, X25519, Ed25519, HKDF-SHA256 and HMAC-SHA256 primitives from a third-party library. It implements application-specific sealed-envelope, file-transfer and voice-session formats. Its source repository is private and public availability of the complete protocol has not been established. Please confirm whether the product is described by EAR 740.17(b)(3)(ii), the applicable ECCN, and whether a BIS classification request is required before distribution through Apple TestFlight to Morocco, alongside domestic US testing. France has been deferred.

La présence de testeurs aux États-Unis ne supprime pas les formalités applicables à une distribution au Maroc. Aucun classement ou document américain n’a été inventé.

## Maroc : vérifier l’opération et les dispenses

La DGSSI distingue les régimes de déclaration et d’autorisation, avec des dispenses dans l’annexe 6 du décret 2-22-687. Cette annexe mentionne notamment certaines importations pour usage personnel, développement, validation ou démonstration. **L’applicabilité de cette dispense aux opérations exactes de NexoBluth n’est pas établie ici** : importation et fourniture ne sont pas interchangeables. Une validation Apple ne vaut pas autorisation marocaine. Faire confirmer la portée des essais envisagés auprès de la DGSSI ou d’un conseil compétent, avant toute affirmation d’exemption ou diffusion plus large.

Question préparée, non envoyée :

> Nous préparons des essais privés au Maroc d’une application iOS de messagerie chiffrée hors Internet, NexoBluth 2.2.0, distribuée par TestFlight par une société dont le compte éditeur Apple est Software4u LLC. Les testeurs téléchargeraient l’app pour valider des échanges Bluetooth. L’application utilise notamment AES-256-GCM et X25519 et ne se limite pas à l’authentification. L’opération envisagée peut-elle relever de la dispense d’importation pour validation prévue à l’annexe 6, IV du décret 2-22-687 ? Quelles formalités s’appliquent à la fourniture de cette bêta aux testeurs ?

## Sources officielles consultées le 17 novembre 2026

- [Apple : documents de conformité selon le chiffrement](https://developer.apple.com/help/app-store-connect/reference/app-information/export-compliance-documentation-for-encryption).
- [Apple : déterminer et charger les documents](https://developer.apple.com/help/app-store-connect/manage-app-information/determine-and-upload-app-encryption-documentation).
- [ANSSI : contrôle relatif à un moyen de cryptologie et démarche officielle](https://cyber.gouv.fr/reglementation/reglementation-identite-confiance-numerique/controles-reglementaires-cryptographie/controle-moyen-de-cryptologie/).
- [ANSSI : notice du formulaire en ligne](https://cyber.gouv.fr/documents/823/260331_Notice_V3.pdf), copie de travail dans `artifacts/conformite/ANSSI-notice-officielle.pdf`.
- [BIS : ENC 740.17(b)(3), protocoles non standard](https://www.bis.gov/learn-support/encryption-controls/license-exception-enc-740.17-b-3).
- [DGSSI : contrôle des moyens et prestations de cryptologie](https://www.dgssi.gov.ma/fr/prestations-et-produits-reglementes/).
- [DGSSI : décret 2-22-687, notamment annexe 6](https://www.dgssi.gov.ma/sites/default/files/legislative/brochure/2024-07/Decree%202-22-687%20in%20french.pdf).
