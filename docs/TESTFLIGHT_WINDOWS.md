# Envoi de NexoBluth à TestFlight depuis Windows

## Fiche Apple

Fiche créée le 17 novembre 2026 : **NexoBluth**, français, iOS, SKU `NEXOBLUTH-IOS`, App Store ID `6835697762`, Bundle ID `com.nexobluth.nexobluth`, équipe `7G674CY6CW` (Software4u LLC).

[Ouvrir TestFlight](https://appstoreconnect.apple.com/teams/b619e181-981a-4859-8c87-c7f1d3453a99/apps/6835697762/testflight).

L'IPA **2.2.0 (8)** issue de la compilation signée nº 4 a été envoyée directement depuis Windows par l'API officielle Apple Build Upload. Aucun Mac supplémentaire ni nouveau runner GitHub n'est nécessaire pour cet envoi. **Traitement réussi le 17 novembre 2026 à 02:54 UTC : état upload `COMPLETE`, build `VALID`, aucune erreur ni avertissement.** Identifiant du build : `141decb2-20c5-41ce-b87a-b29121438b6d`. Le résultat est conservé localement dans `artifacts/NexoBluth-TestFlight-2.2.0-build8.json`.

TestFlight affiche **Informations manquantes** pour le build 8 : le bouton **Gérer** ouvre le questionnaire **Documents sur le chiffrement des apps**. Aucune réponse d'exemption n'a été enregistrée. Le build est techniquement valide, mais pas encore disponible pour les testeurs.

Les premiers testeurs sont prévus en France, au Maroc et aux États-Unis. Le parcours Apple avec France = Oui exige une pièce française. Deux brochures et les réponses techniques ont été préparées ; voir [CHIFFREMENT_TESTFLIGHT.md](CHIFFREMENT_TESTFLIGHT.md). La déclaration définitive et les classifications applicables restent à compléter avec les justificatifs du propriétaire.

Ce chargement ne publie pas l'application sur l'App Store, ne soumet pas de revue bêta et n'invite aucun testeur. Les déclarations de chiffrement et les essais sur un vrai iPhone restent des étapes distinctes.

## Clé d'accès

Le propriétaire a autorisé la création de **NexoBluth TestFlight**, rôle **Développeur**. Les clés d'équipe Apple s'appliquent à toutes les applications de l'équipe ; le script fourni limite ses actions à NexoBluth. La clé n'a pas été enregistrée dans GitHub.

Le téléchargement `.p8` a été protégé avec **Windows DPAPI CurrentUser**, puis supprimé en clair. Le fichier protégé et ses métadonnées non secrètes se trouvent sous `%LOCALAPPDATA%\NexoBluth\appstore\7G674CY6CW`, hors OneDrive. Ne pas déplacer la clé dans le projet, les archives de sources ou une conversation. La copie DPAPI dépend du profil Windows actuel : ce n'est pas une sauvegarde portable.

`tool/protect_apple_api_key.ps1` vérifie une clé privée P-256, effectue un aller-retour de protection DPAPI et refuse l'écrasement d'un fichier existant. `tool/apple_api_crypto.ps1` produit les jetons ES256 uniquement en mémoire, valables dix minutes, et vérifie leur signature localement. Les clés et jetons ne sont pas imprimés.

## Commandes reproductibles

PowerShell **7.5+**, à la racine du projet. `<KEY_ID>` désigne l'identifiant public de la clé dédiée, visible dans App Store Connect ; ce n'est pas le contenu du fichier `.p8`.

```powershell
# Contrôle local de l'empreinte contre le rapport de signature, sans réseau.
pwsh -NoProfile -File tool/upload_testflight.ps1 -Mode Validate

# Lire la fiche et rechercher la version exacte, sans mutation chez Apple.
pwsh -NoProfile -File tool/upload_testflight.ps1 -Mode Inspect -KeyId <KEY_ID>

# Lire l'état du transfert / build et actualiser le rapport local.
pwsh -NoProfile -File tool/upload_testflight.ps1 -Mode Status -KeyId <KEY_ID>

# Envoi explicite : l'IPA 2.2.0 (8) a déjà été envoyée.
# Le script refuse de créer une seconde réservation si la version existe.
pwsh -NoProfile -File tool/upload_testflight.ps1 -Mode Upload -KeyId <KEY_ID>
```

Pour une future compilation, passer `-IpaPath` et `-ValidationPath` avec les fichiers correspondants. Le rapport doit provenir de la vérification de signature CI ; l'empreinte SHA-256 de l'IPA doit lui correspondre. Le script vérifie le Bundle ID, l'équipe, le SKU et la version, puis recherche les versions existantes avant toute réservation. Le journal contient uniquement les identifiants Apple, empreintes et états publics du build. Un transfert interrompu reprend uniquement si la réservation et le journal correspondent. Les parties PUT sont idempotentes ; aucun POST de création n'est relancé à l'aveugle.

L'authentification JWT est envoyée uniquement à `api.appstoreconnect.apple.com`. Les parties IPA suivent les URL HTTPS signées renvoyées par cette API, sans JWT ni cookies. Les redirections sont refusées, les plages d'octets vérifiées et les URL signées exclues des journaux. La confirmation finale utilise `uploaded=true`, comme dans la procédure Apple. Le champ checksum optionnel n'est pas envoyé ; l'empreinte complète est déjà vérifiée localement avant tout transfert.

## Avant de rendre le build testable

- Traitement Apple terminé avec succès : ouvrir le build 2.2.0 (8) dans TestFlight.
- Répondre précisément aux questions de conformité du chiffrement. L'app implémente AES-256-GCM, X25519, HKDF-SHA256 et Ed25519 via des bibliothèques applicatives ; elle ne se limite pas au chiffrement du système Apple. Le protocole applicatif est propre au projet. Ne pas cocher une exemption par défaut, ni ajouter `ITSAppUsesNonExemptEncryption=false` pour masquer une demande Apple.
- Préparer les informations de test et identifier les testeurs. La première distribution externe nécessite une revue bêta Apple. Les invitations doivent être demandées explicitement par le propriétaire.
- Installer TestFlight sur un iPhone compatible iOS 15+, télécharger NexoBluth avec Internet, puis suivre le test hors ligne iPhone ↔ Samsung/Honor dans [INSTALLATION_IPHONE.md](INSTALLATION_IPHONE.md).

## Références

- [Apple : Build Upload API, présentation officielle WWDC25](https://developer.apple.com/videos/play/wwdc2025/324/).
- [Apple : chargement des builds](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds/).
- [Apple : clés App Store Connect API et portée des clés d'équipe](https://developer.apple.com/help/app-store-connect/get-started/app-store-connect-api).
- [Apple : questions et documents relatifs au chiffrement](https://developer.apple.com/help/app-store-connect/manage-app-information/determine-and-upload-app-encryption-documentation).
