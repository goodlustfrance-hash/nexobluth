import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import '../core/invitation.dart';
import 'identity.dart';

/// Signed, sealed envelope: relay nodes never receive the recipient's secret.
final class Envelope {
  Envelope._(this.bytes, this.sender, this.id);
  static const headerLength = 154;
  static const maxLength = 1536;
  final Uint8List bytes;
  final Contact sender;
  final String id;
  String get to => hex(bytes.sublist(94, 110));
  int get kind => bytes[4];
  int get maxHops => bytes[5];
  int get created => ByteData.sublistView(bytes).getUint32(22);
  int get expires => ByteData.sublistView(bytes).getUint32(26);
  bool expired(DateTime now) => expires <= now.millisecondsSinceEpoch ~/ 1000;

  static Future<SecretKey> _key(SecretKey shared, List<int> header) async {
    final raw = await shared.extractBytes();
    if (raw.every((b) => b == 0)) {
      throw const FormatException('Clé publique non valide.');
    }
    return Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
      secretKey: shared,
      nonce: header,
      info: utf8.encode('NexoBluth/sealed-envelope/v2'),
    );
  }

  static Future<Envelope> seal(
    NodeIdentity me,
    Contact to,
    Uint8List content, {
    int kind = 1,
    Duration lifetime = const Duration(days: 1),
    DateTime? now,
  }) async {
    if (kind != 1 && kind != 2 && kind != 3 && kind != 4 ||
        content.isEmpty ||
        content.length > 1024 ||
        kind == 2 && content.length != 16 ||
        lifetime.inSeconds < 60 ||
        lifetime > const Duration(days: 7)) {
      throw const FormatException('Enveloppe hors limites.');
    }
    final ephemeral = await X25519().newKeyPair();
    final header = Uint8List(headerLength);
    header.setRange(0, 4, [78, 88, 66, 2]);
    header[4] = kind;
    header[5] = 6;
    header.setRange(6, 22, secureBytes(16));
    final date = (now ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000;
    ByteData.sublistView(header)
      ..setUint32(22, date)
      ..setUint32(26, date + lifetime.inSeconds);
    header.setRange(30, 62, me.contact.signing);
    header.setRange(62, 94, me.contact.exchange);
    header.setRange(94, 110, unhex(to.id));
    header.setRange(110, 142, (await ephemeral.extractPublicKey()).bytes);
    header.setRange(142, 154, secureBytes(12));
    final shared = await X25519().sharedSecretKey(
      keyPair: ephemeral,
      remotePublicKey: SimplePublicKey(to.exchange, type: KeyPairType.x25519),
    );
    final box = await AesGcm.with256bits().encrypt(
      content,
      secretKey: await _key(shared, header),
      nonce: header.sublist(142),
      aad: header,
    );
    final signed = [...header, ...box.cipherText, ...box.mac.bytes];
    final signature = await Ed25519().sign(signed, keyPair: me.signing);
    final raw = Uint8List.fromList([...signed, ...signature.bytes]);
    return Envelope._(
      raw,
      me.contact,
      hex((await Sha256().hash(raw)).bytes.sublist(0, 16)),
    );
  }

  static Future<Envelope> decode(Uint8List raw, {DateTime? now}) async {
    if (raw.length < 235 ||
        raw.length > maxLength ||
        raw[0] != 78 ||
        raw[1] != 88 ||
        raw[2] != 66 ||
        raw[3] != 2 ||
        (raw[4] != 1 && raw[4] != 2 && raw[4] != 3 && raw[4] != 4) ||
        raw[5] < 1 ||
        raw[5] > 8) {
      throw const FormatException('Enveloppe invalide.');
    }
    final bytes = Uint8List.fromList(raw);
    final sender = await Contact.fromKeys(
      bytes.sublist(30, 62),
      bytes.sublist(62, 94),
      'Contact',
    );
    final env = Envelope._(
      bytes,
      sender,
      hex((await Sha256().hash(bytes)).bytes.sublist(0, 16)),
    );
    final seconds = (now ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000;
    if (env.expires <= seconds ||
        env.created > seconds + 300 ||
        env.expires <= env.created ||
        env.expires - env.created > 7 * 86400) {
      throw const FormatException('Enveloppe expirée ou date invalide.');
    }
    if (!await Ed25519().verify(
      bytes.sublist(0, bytes.length - 64),
      signature: Signature(
        bytes.sublist(bytes.length - 64),
        publicKey: SimplePublicKey(sender.signing, type: KeyPairType.ed25519),
      ),
    )) {
      throw const FormatException('Signature invalide.');
    }
    return env;
  }

  Future<Uint8List> open(NodeIdentity me) async {
    if (to != me.contact.id) {
      throw StateError('Ce message appartient à un autre destinataire.');
    }
    final shared = await X25519().sharedSecretKey(
      keyPair: me.exchange,
      remotePublicKey: SimplePublicKey(
        bytes.sublist(110, 142),
        type: KeyPairType.x25519,
      ),
    );
    final plain = await AesGcm.with256bits().decrypt(
      SecretBox(
        bytes.sublist(headerLength, bytes.length - 80),
        nonce: bytes.sublist(142, 154),
        mac: Mac(bytes.sublist(bytes.length - 80, bytes.length - 64)),
      ),
      secretKey: await _key(shared, bytes.sublist(0, headerLength)),
      aad: bytes.sublist(0, headerLength),
    );
    if (kind == 2 && plain.length != 16 ||
        (kind == 1 || kind == 3 || kind == 4) &&
            (plain.isEmpty || plain.length > 1024)) {
      throw const FormatException('Contenu invalide.');
    }
    return Uint8List.fromList(plain);
  }
}
