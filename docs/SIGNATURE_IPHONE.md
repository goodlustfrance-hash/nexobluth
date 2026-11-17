# Compilation iPhone signée depuis Windows

Le workflow manuel `.github/workflows/ios-sign.yml` fabrique une IPA de distribution App Store Connect. Il ne charge pas la version chez Apple et n'invite aucun testeur. La première exécution produit NexoBluth 2.2.0 (5), puis le numéro de build augmente à chaque nouveau lancement.

## Identité vérifiée le 17 novembre 2026

- Équipe : `7G674CY6CW`, Software4u LLC.
- Bundle ID : `com.nexobluth.nexobluth`.
- Certificat Apple Distribution : empreinte SHA-1 `1D403569E907EA28A095A3565498E4D9FC3BEBCF`, expiration le 17 novembre 2027 à 01:51:41 UTC.
- Profil App Store : `NexoBluth App Store`, UUID `4955bb8c-5d3f-46da-80fc-e84053d5b149`, même expiration.
- La signature CMS du profil, son application, ses droits TestFlight/Keychain et son certificat ont été vérifiés. Le P12 exporté a réussi un essai local de signature/vérification.

Ces contrôles locaux ne constituent pas encore une compilation Xcode signée. Le résultat effectif est donné par le workflow et son rapport `iOS-signed-validation.json`.

## Préparation locale

`tool/create_apple_csr.ps1` crée une demande CSR publique et une clé RSA privée chiffrée. `tool/prepare_apple_signing.ps1` assemble le certificat Apple et la clé correspondante en P12 chiffré. Ces scripts ne font aucun envoi réseau. Ils refusent d'écraser les clés existantes.

Les éléments privés restent sous `%LOCALAPPDATA%\NexoBluth\signing\7G674CY6CW`, hors de OneDrive et du projet. Les mots de passe et les trois valeurs CI sont protégés par Windows DPAPI pour l'utilisateur courant. Ne pas supprimer le profil Windows avant d'avoir une sauvegarde de signature protégée et récupérable. Les scripts de publication des sources excluent les clés, certificats et profils.

## Trois secrets GitHub Actions

Dans le dépôt privé `goodlustfrance-hash/nexobluth`, utiliser **Settings → Secrets and variables → Actions → New repository secret** :

| Nom | Valeur |
| --- | --- |
| `NEXO_IOS_CERTIFICATE_BASE64` | P12 chiffré encodé en Base64 |
| `NEXO_IOS_CERTIFICATE_PASSWORD` | Mot de passe aléatoire du P12 |
| `NEXO_IOS_PROFILE_BASE64` | Profil `.mobileprovision` encodé en Base64 |

Ne mettre aucune de ces valeurs dans le dépôt, une issue, une description de workflow ou un chat. L'ensemble certificat/clé et mot de passe permet de signer au nom de l'équipe Apple : l'enregistrement dans GitHub nécessite l'accord explicite du propriétaire. Les workflows autorisés du dépôt peuvent utiliser ces secrets. Le certificat Apple Distribution appartient à l'équipe ; le workflow limite son utilisation à NexoBluth mais le certificat lui-même n'est pas limité à un seul Bundle ID.

Le mot de passe du trousseau temporaire est généré à chaque exécution et n'a pas besoin d'un quatrième secret. Le workflow ne reçoit aucune clé API App Store Connect ni mot de passe Apple.

## Construction et contrôles

Lancer **Actions → NexoBluth iOS - IPA signee pour TestFlight → Run workflow**, branche `main`. Durée maximale : 40 minutes, sur `macos-26`, sans modifier les budgets du compte. Aucun lancement automatique lors d'un push.

Le workflow vérifie la révision exacte de Flutter 3.50.0, les dépendances verrouillées, les tests et l'analyse. Il contrôle le profil et le certificat attendu, importe le P12 dans un trousseau temporaire et configure uniquement les trois configurations du target `Runner`. Il conserve les identifiants et le groupe Keychain existants.

Après export, il vérifie la signature complète de l'IPA, son certificat, le profil embarqué, les droits Keychain/TestFlight, les permissions et les symboles Opus. Une archive `.xcarchive` sans IPA exportée fait échouer le contrôle. Le nettoyage du trousseau et des profils temporaires s'exécute aussi après échec.

L'artefact privé `NexoBluth-iOS-SIGNED-N` contient l'IPA, les dSYM et le rapport de validation, pendant sept jours. Il ne contient aucune clé privée ni mot de passe. L'IPA contient normalement son certificat public et son profil de distribution.

## Après la compilation

Créer la fiche NexoBluth dans App Store Connect, configurer un moyen de chargement autorisé, charger l'IPA, répondre aux questions de chiffrement puis organiser le test TestFlight. La compilation signée n'est ni une publication App Store ni une validation Bluetooth/microphone sur iPhone réel.

Références : [GitHub, signature Xcode sur un runner macOS](https://docs.github.com/en/actions/how-tos/deploy/deploy-to-third-party-platforms/sign-xcode-applications), [Apple, profil App Store Connect](https://developer.apple.com/help/account/provisioning-profiles/create-an-app-store-provisioning-profile/), [Flutter, distribution iOS](https://docs.flutter.dev/deployment/ios).
