import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import 'invitation.dart';

/// PSK-authenticated transcript. Fresh nonces on both phones bind each session.
final class SessionCrypto {
  SessionCrypto(this.invitation);
  final Invitation invitation;
  final _aes = AesGcm.with256bits();
  SecretKey? _sendKey;
  SecretKey? _receiveKey;
  int _sendSequence = 0;
  int _receiveSequence = 0;
  Uint8List? _context;

  Future<Uint8List> proof(
    String role,
    Uint8List clientNonce,
    Uint8List hostNonce,
  ) async {
    final mac = await Hmac.sha256().calculateMac([
      ...utf8.encode('NexoBluth/v1/proof/$role'),
      ...invitation.room,
      ...clientNonce,
      ...hostNonce,
    ], secretKey: SecretKey(invitation.secret));
    return Uint8List.fromList(mac.bytes);
  }

  Future<bool> verify(
    String role,
    Uint8List clientNonce,
    Uint8List hostNonce,
    List<int> received,
  ) async {
    final expected = await proof(role, clientNonce, hostNonce);
    if (received.length != expected.length) return false;
    var difference = 0;
    for (var i = 0; i < expected.length; i++) {
      difference |= expected[i] ^ received[i];
    }
    return difference == 0;
  }

  Future<void> derive(
    Uint8List clientNonce,
    Uint8List hostNonce, {
    required bool host,
  }) async {
    _context = Uint8List.fromList([
      ...invitation.room,
      ...clientNonce,
      ...hostNonce,
    ]);
    Future<SecretKey> key(String direction) =>
        Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
          secretKey: SecretKey(invitation.secret),
          nonce: _context!,
          info: utf8.encode('NexoBluth/v1/AES-256-GCM/$direction'),
        );
    _sendKey = await key(host ? 'host-to-client' : 'client-to-host');
    _receiveKey = await key(host ? 'client-to-host' : 'host-to-client');
    _sendSequence = 0;
    _receiveSequence = 0;
  }

  Uint8List _nonce(int sequence) {
    final nonce = Uint8List(12);
    ByteData.sublistView(nonce).setUint32(8, sequence);
    return nonce;
  }

  Future<Uint8List> encrypt(Map<String, Object?> message) async {
    if (_sendKey == null || _sendSequence == 0xffffffff) {
      throw StateError('Session absente ou compteur épuisé.');
    }
    final header = Uint8List(5)..[0] = 0x20;
    final seq = ++_sendSequence;
    ByteData.sublistView(header).setUint32(1, seq);
    final box = await _aes.encrypt(
      utf8.encode(jsonEncode(message)),
      secretKey: _sendKey!,
      nonce: _nonce(seq),
      aad: [..._context!, ...header],
    );
    return Uint8List.fromList([...header, ...box.cipherText, ...box.mac.bytes]);
  }

  Future<Map<String, dynamic>> decrypt(Uint8List packet) async {
    if (_receiveKey == null || packet.length < 22 || packet[0] != 0x20) {
      throw const FormatException('Message chiffré invalide.');
    }
    final seq = ByteData.sublistView(packet).getUint32(1);
    if (seq <= _receiveSequence) throw const FormatException('Message rejoué.');
    final plain = await _aes.decrypt(
      SecretBox(
        packet.sublist(5, packet.length - 16),
        nonce: _nonce(seq),
        mac: Mac(packet.sublist(packet.length - 16)),
      ),
      secretKey: _receiveKey!,
      aad: [..._context!, ...packet.sublist(0, 5)],
    );
    final object = jsonDecode(utf8.decode(plain));
    if (object is! Map<String, dynamic>) {
      throw const FormatException('Contenu de message invalide.');
    }
    _receiveSequence = seq; // Advance only after authenticating the tag.
    return object;
  }
}
