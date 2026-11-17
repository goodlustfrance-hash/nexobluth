"""Generate factual, unsigned NexoBluth brochures for a cryptology filing.

No personal credentials, official certificate or legal classification is produced.
Run with the bundled Python runtime (ReportLab and pypdf).
"""
from pathlib import Path
from xml.sax.saxutils import escape
from reportlab.lib import colors
from reportlab.lib.styles import getSampleStyleSheet, ParagraphStyle
from reportlab.lib.enums import TA_LEFT
from reportlab.lib.pagesizes import A4
from reportlab.platypus import SimpleDocTemplate, Paragraph, Spacer, Table, TableStyle, PageBreak
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from pypdf import PdfReader

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / 'output' / 'pdf'
OUT.mkdir(parents=True, exist_ok=True)
FONTS = Path('C:/Windows/Fonts')
pdfmetrics.registerFont(TTFont('Nexo', str(FONTS / 'arial.ttf')))
pdfmetrics.registerFont(TTFont('NexoBold', str(FONTS / 'arialbd.ttf')))
pdfmetrics.registerFontFamily('Nexo', normal='Nexo', bold='NexoBold')
NAVY = colors.HexColor('#132B45')
TEAL = colors.HexColor('#007C83')
GRAY = colors.HexColor('#536273')
PALE = colors.HexColor('#EDF5F7')
styles = getSampleStyleSheet()
styles.add(ParagraphStyle(name='NTitle', fontName='NexoBold', fontSize=25, leading=29, textColor=NAVY, spaceAfter=13))
styles.add(ParagraphStyle(name='NSub', fontName='Nexo', fontSize=11, leading=15, textColor=GRAY, spaceAfter=13))
styles.add(ParagraphStyle(name='NH', fontName='NexoBold', fontSize=12, leading=16, textColor=TEAL, spaceBefore=11, spaceAfter=6))
styles.add(ParagraphStyle(name='NP', fontName='Nexo', fontSize=9.6, leading=14, textColor=NAVY, spaceAfter=7))
styles.add(ParagraphStyle(name='NSmall', fontName='Nexo', fontSize=8.3, leading=11.6, textColor=GRAY, spaceAfter=5))
styles.add(ParagraphStyle(name='NCell', fontName='Nexo', fontSize=8.4, leading=11.6, textColor=NAVY))
styles.add(ParagraphStyle(name='NHead', fontName='NexoBold', fontSize=8.5, leading=11.6, textColor=colors.white))

def p(text, style='NP'):
    return Paragraph(escape(text).replace('\n', '<br/>'), styles[style])

def section(title, text):
    return [p(title, 'NH'), p(text)]

def table(rows, widths):
    cells = [[p(t, 'NHead' if i == 0 else 'NCell') for t in row] for i, row in enumerate(rows)]
    t = Table(cells, colWidths=widths, hAlign='LEFT', repeatRows=1)
    t.setStyle(TableStyle([
        ('BACKGROUND', (0,0), (-1,0), NAVY),
        ('ROWBACKGROUNDS', (0,1), (-1,-1), [PALE, colors.white]),
        ('VALIGN', (0,0), (-1,-1), 'TOP'),
        ('LEFTPADDING', (0,0), (-1,-1), 9), ('RIGHTPADDING', (0,0), (-1,-1), 9),
        ('TOPPADDING', (0,0), (-1,-1), 7), ('BOTTOMPADDING', (0,0), (-1,-1), 7),
        ('LINEBELOW', (0,-1), (-1,-1), 0.5, colors.HexColor('#C9DAE0')),
    ]))
    return t

def footer(canvas, doc):
    canvas.setStrokeColor(TEAL)
    canvas.setLineWidth(1)
    canvas.line(44, 44, A4[0]-44, 44)
    canvas.setFont('Nexo', 7.3)
    canvas.setFillColor(GRAY)
    canvas.drawString(44, 30, 'NexoBluth 2.2.0 | 17 novembre 2026 | Préparé pour validation du déclarant')
    canvas.drawRightString(A4[0]-44, 30, str(doc.page))

def build(name, story, pages):
    path = OUT / name
    SimpleDocTemplate(str(path), pagesize=A4, leftMargin=44, rightMargin=44,
                      topMargin=42, bottomMargin=62, title=name.replace('.pdf',''),
                      author='NexoBluth / Software4u LLC').build(story, onFirstPage=footer, onLaterPages=footer)
    reader = PdfReader(path)
    assert len(reader.pages) == pages, (name, len(reader.pages))
    assert all(page.extract_text().strip() for page in reader.pages)
    assert not reader.get_fields()
    print(f'{path}: {len(reader.pages)} pages, {path.stat().st_size} bytes')

commercial = [p('NexoBluth', 'NTitle'), p('Présentation du produit\nMessagerie privée de proximité - version 2.2.0', 'NSub')]
commercial += section('Usage et public visés', 'Application mobile destinée aux personnes souhaitant échanger des messages entre appareils proches sans accès Internet. La version décrite est une bêta destinée à des essais en France, au Maroc et aux États-Unis. Le compte de distribution Apple est celui de Software4u LLC ; la mise à disposition via TestFlight reste conditionnée aux formalités applicables.')
commercial += section('Fonctionnement', 'Les téléphones découvrent leurs voisins par Bluetooth Low Energy. L’utilisateur ajoute ses contacts par carte QR ou code et vérifie leurs empreintes. Les textes peuvent être conservés puis relayés par des appareils volontaires lors de rencontres ultérieures. Un relais ne dispose pas des clés privées du destinataire.')
commercial += [table([
    ['Fonction', 'Périmètre de la version 2.2.0'],
    ['Textes', 'Conversations individuelles, reçus et relais différés par maillage Bluetooth.'],
    ['Photos, documents et vidéos', 'Transfert chiffré direct Bluetooth, avec acceptation du destinataire, jusqu’à 25 Mo par fichier.'],
    ['Messages vocaux', 'Enregistrement local jusqu’à 60 secondes, puis envoi comme pièce jointe chiffrée.'],
    ['Talkie-walkie', 'Audio direct chiffré, chacun parle à son tour ; application ouverte.'],
    ['Extension LoRa', 'Textes via des boîtiers Meshtastic compatibles, fournis séparément. Pas de voix ni de fichiers sur LoRa.'],
], [135, 372])]
commercial += section('Conditions d’utilisation et limites', 'Android et iOS partagent le protocole de l’application. La cible iPhone est iOS 15 ou ultérieur. Aucun compte de messagerie, serveur applicatif ou abonnement réseau n’est requis pour converser à portée radio. Internet reste nécessaire pour télécharger l’application via TestFlight. Le logiciel ne crée pas de couverture mondiale : un chemin de relais ou un déplacement physique est indispensable. Ce n’est pas un service de secours garanti.')
commercial += [p('État de validation : IPA iOS 2.2.0 (build 8) signée et traitée comme valide par Apple. Les tests radio et audio sur un vrai iPhone restent à réaliser. Aucune certification de sécurité ni autorisation administrative n’est revendiquée par cette brochure.', 'NSmall')]
build('NexoBluth-2.2.0-brochure-produit.pdf', commercial, 1)

technical = [p('NexoBluth\nFonctions cryptographiques', 'NTitle'), p('Brochure technique | Version iOS 2.2.0 (build 8)\nÉdition du 17 novembre 2026 - document non signé', 'NSub')]
technical += section('1. Identification et périmètre', 'Moyen logiciel de messagerie privée sur Android et iOS. Compte éditeur Apple : Software4u LLC, équipe 7G674CY6CW. Bundle ID : com.nexobluth.nexobluth. App Store ID : 6835697762. La description vise le code du build 8, commit 141dd6d90c6691a73d84f97aff498fce9626e046. Les logiciels et radios des accessoires Meshtastic constituent des composants externes à documenter séparément selon leur modèle et firmware.')
technical += section('2. Fonctions assurées', 'Confidentialité des contenus transmis et du coffre local ; authentification des expéditeurs ; contrôle d’intégrité des messages, fichiers et trames audio ; signatures applicatives des enveloppes. L’application ne fournit pas un service de signature électronique qualifiée. Le chiffrement du contenu est réalisé dans la couche applicative, indépendamment de la protection éventuelle du transport Bluetooth.')
technical += [table([
    ['Primitive / mode', 'Paramètres', 'Utilisation'],
    ['AES-GCM', 'Clé de 256 bits ; nonce de 96 bits ; tag de 128 bits.', 'Contenus des enveloppes, blocs de fichiers, audio direct et coffre local.'],
    ['X25519', 'Curve25519 ; clés publiques de 32 octets ; graines privées locales de 32 octets.', 'Accord de secret entre une clé éphémère d’expéditeur et la clé durable du destinataire.'],
    ['Ed25519', 'Graine de 32 octets ; clé publique de 32 octets ; signature de 64 octets.', 'Signature et vérification des enveloppes.'],
    ['HKDF-SHA256', 'Sortie de 32 octets ; sels et labels de contexte propres à chaque usage.', 'Dérivation des clés AES et des clés de contrôle.'],
    ['HMAC-SHA256', 'Clés de 32 octets ; résultat de 32 octets.', 'Authentification des contrôles de transfert et du talkie-walkie.'],
    ['SHA-256', 'Empreinte de 256 bits ; certains identifiants utilisent les 16 premiers octets.', 'Identifiants de contacts/enveloppes et vérification des fichiers.'],
], [110, 184, 213])]
technical += [p('La longueur d’une graine ou d’une représentation de clé de courbe elliptique ne doit pas être interprétée comme une sécurité symétrique de 256 bits.', 'NSmall')]
technical += section('3. Composants logiciels', 'Flutter 3.50.0 / Dart 3.14.0 ; bibliothèque cryptography 2.9.0 intégrée à l’application ; flutter_secure_storage 11.2.0 pour l’accès au stockage de clés du système. Les primitives citées ne sont pas réinventées par NexoBluth. Leurs formats d’assemblage, échanges et labels de dérivation constituent toutefois un protocole applicatif propre au projet.')
technical += [PageBreak(), p('Clés et échanges', 'NTitle'), p('Description technique des traitements', 'NSub')]
technical += section('4. Génération et stockage des clés', 'À l’installation, deux graines aléatoires de 32 octets créent l’identité Ed25519 et X25519. Les octets aléatoires applicatifs proviennent de Random.secure ; les opérations de génération de clés utilisent la bibliothèque cryptography. Les graines privées, contacts et messages sont enregistrés dans le coffre AES-256-GCM. Sa clé de 32 octets est conservée via le stockage sécurisé natif. Sur iOS, l’accès Keychain est configuré first_unlock_this_device ; le répertoire applicatif est exclu des sauvegardes et protégé jusqu’au premier déverrouillage après démarrage.')
technical += section('5. Échange des contacts', 'Les cartes publiques NX2 contiennent les clés Ed25519 et X25519, le nom et un identifiant dérivé par SHA-256. Elles s’échangent par QR ou code. L’utilisateur compare l’empreinte et ajoute le contact des deux côtés. Les cartes NX2 ne contiennent pas de clé privée. Il n’existe pas d’annuaire central ni d’autorité de certification applicative pour ces contacts.')
technical += section('6. Enveloppes de messages', 'Pour chaque enveloppe, l’expéditeur génère une paire X25519 éphémère et calcule un secret partagé avec la clé X25519 du destinataire. HKDF-SHA256 dérive une clé AES de 32 octets avec l’en-tête comme sel et le label NexoBluth/sealed-envelope/v2. Le contenu est chiffré par AES-256-GCM avec un nonce aléatoire de 12 octets et l’en-tête comme données associées authentifiées. Ed25519 signe l’ensemble en-tête, contenu chiffré et tag. Le destinataire vérifie le format, les dates, la signature et le tag avant d’utiliser le contenu.')
technical += section('7. Relais et transport', 'Les textes, reçus et certaines offres de transfert utilisent des enveloppes signées et chiffrées. Les voisins peuvent conserver les enveloppes pour un relais différé. Les en-têtes exposent des métadonnées de routage, dont des clés publiques, un identifiant de destinataire et des dates ; ce format ne promet pas l’anonymat des métadonnées. Les enveloppes sont fragmentées et réassemblées au-dessus de Bluetooth LE / GATT. L’extension Meshtastic transporte les textes via sa PhoneAPI BLE et un port applicatif privé ; les canaux avec pont MQTT configuré sont refusés par la garde de l’application.')
technical += section('8. Pièces jointes et vocaux enregistrés', 'Une clé maîtresse aléatoire de 32 octets et un sel de 16 octets sont créés pour chaque fichier. HKDF-SHA256 dérive des clés distinctes pour le contenu et les contrôles. Le manifeste, contenant la clé du fichier, est envoyé dans une enveloppe chiffrée au destinataire. Chaque bloc de 4 096 octets au maximum est chiffré par AES-GCM avec un nonce aléatoire de 12 octets ; le sel, la taille et l’index sont authentifiés. Les fichiers sont limités à 25 Mo et vérifiés par SHA-256. Les vocaux sont encodés en AAC/M4A avant le même traitement. Les fichiers et vocaux nécessitent une liaison Bluetooth directe et ne passent pas par LoRa.')
technical += [PageBreak(), p('Audio, stockage et portée', 'NTitle'), p('Éléments utiles à l’examen du moyen de cryptologie', 'NSub')]
technical += section('9. Audio talkie-walkie', 'L’appelant crée une clé maîtresse de session aléatoire de 32 octets, envoyée dans une offre chiffrée au contact. Le destinataire répond avec un nonce frais de 16 octets. Les contrôles utilisent HMAC-SHA256 et des numéros de séquence. HKDF-SHA256 dérive deux clés AES séparées par direction, session et nonce de réponse. Chaque trame Opus est chiffrée par AES-GCM ; le nonce de 12 octets encode le compteur de trames, et l’en-tête est authentifié. Les trames rejouées et les mauvais tours de parole sont refusés. L’audio est mono 16 kHz, par trames de 40 ms ; une prise dure au plus 30 secondes et une session au plus 15 minutes.')
technical += section('10. Traitements avant et après chiffrement', 'Les textes sont encodés en UTF-8. Les enregistrements vocaux sont compressés en AAC/M4A et l’audio direct en Opus avant chiffrement. Les pièces jointes choisies par l’utilisateur sont traitées comme des octets et découpées en blocs ; le protocole n’ajoute pas une compression générale. Après chiffrement, les données sont encapsulées dans les formats applicatifs puis fragmentées pour le transport radio. Après réception et vérification, elles sont déchiffrées, réassemblées et affichées ou décodées localement. L’ouverture ou l’export d’un fichier peut créer une copie déchiffrée accessible à l’application choisie par l’utilisateur.')
technical += section('11. Persistance et limites de protection', 'Le coffre conserve deux instantanés authentifiés alternés pour résister aux interruptions d’écriture. Une clé absente ou un coffre illisible ne provoquent pas une réinitialisation silencieuse. Aucun mécanisme de séquestre ni serveur de récupération des clés n’est implémenté. Les clés doivent être présentes en mémoire pendant leur utilisation ; aucune garantie d’effacement mémoire complet ou de résistance à un appareil compromis n’est revendiquée. La compromission ultérieure de la clé X25519 durable d’un destinataire peut permettre de déchiffrer des enveloppes anciennes conservées : ce protocole n’est pas une double ratchet.')
technical += section('12. État du produit et classification à confirmer', 'Le build iOS a été compilé, signé, puis traité comme valide par Apple. Des tests logiciels et un test natif du codec sur simulateur ont réussi ; les essais Bluetooth, microphone et haut-parleur sur iPhone réel restent à réaliser. Aucune certification FIPS, ANSSI ou qualification cryptographique n’est revendiquée. La présence de primitives publiées ne classe pas à elle seule le protocole propre à NexoBluth. Le dépôt des sources est privé ; la classification export du produit, notamment au regard des protocoles non publiés, doit être confirmée avant la déclaration définitive.')
technical += [p('Sources techniques vérifiées', 'NH'), p('Code du build 8 : lib/mesh/identity.dart, lib/mesh/envelope.dart, lib/storage/vault.dart, lib/files/attachment.dart, lib/files/blob_store.dart, lib/voice/live_crypto.dart, lib/voice/live_controller.dart, lib/voice/voice_note.dart, ios/Runner/AppDelegate.swift, pubspec.lock. Description complémentaire : docs/ARCHITECTURE.md, docs/FICHIERS.md et docs/VOIX.md.', 'NSmall'), p('Références des primitives : NIST SP 800-38D (GCM), RFC 7748 (X25519), RFC 8032 (Ed25519), RFC 5869 (HKDF). Références officielles : csrc.nist.gov/pubs/sp/800/38/d/final ; rfc-editor.org/rfc/rfc7748 ; rfc-editor.org/rfc/rfc8032 ; rfc-editor.org/rfc/rfc5869.', 'NSmall')]
build('NexoBluth-2.2.0-brochure-technique-chiffrement.pdf', technical, 3)
