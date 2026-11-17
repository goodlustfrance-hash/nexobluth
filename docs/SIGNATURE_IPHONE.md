# Compilation iPhone signée depuis Windows

Le workflow manuel `.github/workflows/ios-sign.yml` fabrique une IPA de distribution App Store Connect. Il ne charge pas la version chez Apple et n'invite aucun testeur. Le numéro de build est égal au numéro d'exécution du workflow plus quatre.

**Compilation signée réussie le 17 novembre 2026 : NexoBluth 2.2.0 (8)**, [exécution nº 4](https://github.com/goodlustfrance-hash/nexobluth/actions/runs/44003453281), durée 2 min 47 s. L'IPA a été téléchargée, son empreinte comparée au rapport du Mac et son contenu revérifié sous Windows. Fichier local : `artifacts/NexoBluth-2.2.0-build8-AppStore.ipa`, 24 719 502 octets. SHA-256 : `4c21b88990d3a66313f9042f1a6f34bc8bfad250f0545bafb9f02f87dd409212`. Elle a ensuite été envoyée à App Store Connect depuis Windows ; voir [TESTFLIGHT_WINDOWS.md](TESTFLIGHT_WINDOWS.md).

## Identité vérifiée le 17 novembre 2026

- Équipe : `7G674CY6CW`, Software4u LLC.
- Bundle ID : `com.nexobluth.nexobluth`.
- Certificat Apple Distribution : empreinte SHA-1 `1D403569E907EA28A095A3565498E4D9FC3BEBCF`, expiration le 17 novembre 2027 à 01:51:41 UTC.
- Profil App Store : `NexoBluth App Store`, UUID `4955bb8c-5d3f-46da-80fc-e84053d5b149`, même expiration.
- La signature CMS du profil, son application, ses droits TestFlight/Keychain et son certificat ont été vérifiés. Le P12 exporté a réussi un essai local de signature/vérification.

La compilation Xcode, l'export App Store et la vérification complète de l'IPA sont réussis. Rapport local : `artifacts/NexoBluth-iOS-build8-validation.json`. Les essais Bluetooth et audio sur un vrai iPhone restent distincts.

## Préparation locale

`tool/create_apple_csr.ps1` crée une demande CSR publique et une clé RSA privée chiffrée. `tool/prepare_apple_signing.ps1` assemble le certificat Apple et la clé correspondante en P12 chiffré. Ces scripts ne font aucun envoi réseau. Ils refusent d'écraser les clés existantes.

La copie locale des éléments privés est sous `%LOCALAPPDATA%\NexoBluth\signing\7G674CY6CW`, hors de OneDrive et du projet. Les mots de passe et les trois valeurs CI y sont protégés par Windows DPAPI pour l'utilisateur courant. Ne pas supprimer le profil Windows avant d'avoir une sauvegarde de signature protégée et récupérable. Les scripts de publication des sources excluent les clés, certificats et profils.

## Trois secrets GitHub Actions

Dans le dépôt privé `goodlustfrance-hash/nexobluth`, utiliser **Settings → Secrets and variables → Actions → New repository secret** :

| Nom | Valeur |
| --- | --- |
| `NEXO_IOS_CERTIFICATE_BASE64` | P12 chiffré encodé en Base64 |
| `NEXO_IOS_CERTIFICATE_PASSWORD` | Mot de passe aléatoire du P12 |
| `NEXO_IOS_PROFILE_BASE64` | Profil `.mobileprovision` encodé en Base64 |

Ne mettre aucune de ces valeurs dans le dépôt, une issue, une description de workflow ou un chat. L'ensemble certificat/clé et mot de passe permet de signer au nom de l'équipe Apple : l'enregistrement dans GitHub nécessite l'accord explicite du propriétaire. Les workflows autorisés du dépôt peuvent utiliser ces secrets. Le certificat Apple Distribution appartient à l'équipe ; le workflow limite son utilisation à NexoBluth mais le certificat lui-même n'est pas limité à un seul Bundle ID.

Le mot de passe du trousseau temporaire est généré à chaque exécution et n'a pas besoin d'un quatrième secret. Le workflow ne reçoit aucune clé API App Store Connect ni mot de passe Apple.

Les trois secrets ont été enregistrés le 17 novembre 2026 après autorisation explicite du propriétaire. Leur transfert a utilisé une enveloppe AES-256-GCM avec clé RSA éphémère, supprimée ensuite ; aucun fichier de transfert en clair n'a été créé. GitHub les a reconnus et le Mac a importé l'identité attendue avec succès.

## Construction et contrôles

Lancer **Actions → NexoBluth iOS - IPA signee pour TestFlight → Run workflow**, branche `main`. Durée maximale : 40 minutes, sur `macos-26`, sans modifier les budgets du compte. Aucun lancement automatique lors d'un push.

Le workflow vérifie la révision exacte de Flutter 3.50.0, les dépendances verrouillées, les tests et l'analyse. Il contrôle le profil et le certificat attendu, importe le P12 dans un trousseau temporaire et configure uniquement les trois configurations du target `Runner`. Il conserve les identifiants et le groupe Keychain existants.

Après export, il vérifie la signature complète de l'IPA, son certificat, le profil embarqué, les droits Keychain/TestFlight, les permissions et les symboles Opus. Une archive `.xcarchive` sans IPA exportée fait échouer le contrôle. Le nettoyage du trousseau et des profils temporaires s'exécute aussi après échec.

Le Mac hébergé peut déjà contenir l'intermédiaire public Apple G3 : l'import réutilise ce doublon uniquement après comparaison exacte du certificat DER. La vérification du signataire extrait la chaîne avec l'option `codesign --extract-certificates=prefix` puis compare l'empreinte du certificat feuille à celle attendue.

L'artefact privé `NexoBluth-iOS-SIGNED-N` contient l'IPA, les dSYM et le rapport de validation, pendant sept jours. Il ne contient aucune clé privée ni mot de passe. L'IPA contient normalement son certificat public et son profil de distribution.

## Après la compilation

La fiche NexoBluth est créée et l'IPA chargée avec la clé App Store Connect dédiée, protégée localement sur Windows. La procédure, l'état Apple et les étapes de test sont dans [TESTFLIGHT_WINDOWS.md](TESTFLIGHT_WINDOWS.md). La compilation signée et le chargement ne constituent ni une publication App Store ni une validation Bluetooth/microphone sur iPhone réel.

Références : [GitHub, signature Xcode sur un runner macOS](https://docs.github.com/en/actions/how-tos/deploy/deploy-to-third-party-platforms/sign-xcode-applications), [Apple, profil App Store Connect](https://developer.apple.com/help/account/provisioning-profiles/create-an-app-store-provisioning-profile/), [Flutter, distribution iOS](https://docs.flutter.dev/deployment/ios).
