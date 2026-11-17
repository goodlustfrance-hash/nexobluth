import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import '../core/invitation.dart';

String hex(List<int> value) =>
    value.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
Uint8List unhex(String value) {
  if (!RegExp(r'^[a-f0-9]{32}$').hasMatch(value)) {
    throw const FormatException('Identifiant invalide.');
  }
  return Uint8List.fromList(
    List.generate(
      16,
      (i) => int.parse(value.substring(i * 2, i * 2 + 2), radix: 16),
    ),
  );
}

final class Contact {
  Contact._(this.id, this.name, this.signing, this.exchange);
  final String id;
  String name;
  final Uint8List signing;
  final Uint8List exchange;
  bool blocked = false;

  static Future<Contact> fromKeys(
    List<int> signing,
    List<int> exchange,
    String name,
  ) async {
    if (signing.length != 32 ||
        exchange.length != 32 ||
        utf8.encode(name).length > 64) {
      throw const FormatException('Contact invalide.');
    }
    final hash = await Sha256().hash([...signing, ...exchange]);
    return Contact._(
      hex(hash.bytes.take(16).toList()),
      name.trim(),
      Uint8List.fromList(signing),
      Uint8List.fromList(exchange),
    );
  }

  String get code =>
      'NX2-${base64Url.encode([...signing, ...exchange, ...utf8.encode(name)])}';
  String get fingerprint => id
      .toUpperCase()
      .replaceAllMapped(RegExp('.{4}'), (m) => '${m[0]} ')
      .trim();

  static Future<Contact> parse(String input) async {
    final code = input.trim();
    if (!code.startsWith('NX2-') || code.length > 180) {
      throw const FormatException('Carte NexoBluth 2 invalide.');
    }
    final bytes = base64Url.decode(base64Url.normalize(code.substring(4)));
    if (bytes.length < 64 || bytes.length > 128) {
      throw const FormatException('Carte incomplète.');
    }
    return fromKeys(
      bytes.sublist(0, 32),
      bytes.sublist(32, 64),
      utf8.decode(bytes.sublist(64)),
    );
  }

  Map<String, Object?> toJson() => {'code': code, 'blocked': blocked};
  static Future<Contact> fromJson(Map<String, dynamic> data) async {
    final contact = await parse(data['code'] as String);
    contact.blocked = data['blocked'] == true;
    return contact;
  }
}

final class NodeIdentity {
  NodeIdentity._(
    this.signSeed,
    this.exchangeSeed,
    this.signing,
    this.exchange,
    this.contact,
  );
  final Uint8List signSeed;
  final Uint8List exchangeSeed;
  final SimpleKeyPair signing;
  final SimpleKeyPair exchange;
  final Contact contact;

  static Future<NodeIdentity> create(String name) => restore({
    'sign': base64Url.encode(secureBytes(32)),
    'exchange': base64Url.encode(secureBytes(32)),
    'name': name,
  });

  static Future<NodeIdentity> restore(Map<String, dynamic> data) async {
    final signSeed = base64Url.decode(data['sign'] as String);
    final exchangeSeed = base64Url.decode(data['exchange'] as String);
    if (signSeed.length != 32 || exchangeSeed.length != 32) {
      throw const FormatException('Identité corrompue.');
    }
    final signing = await Ed25519().newKeyPairFromSeed(signSeed);
    final exchange = await X25519().newKeyPairFromSeed(exchangeSeed);
    final contact = await Contact.fromKeys(
      (await signing.extractPublicKey()).bytes,
      (await exchange.extractPublicKey()).bytes,
      data['name'] as String,
    );
    return NodeIdentity._(signSeed, exchangeSeed, signing, exchange, contact);
  }

  Map<String, Object?> toJson() => {
    'sign': base64Url.encode(signSeed),
    'exchange': base64Url.encode(exchangeSeed),
    'name': contact.name,
  };
}
