import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import '../files/attachment.dart';
import '../mesh/identity.dart';

const liveCodec = 'opus-16000-mono-40ms-100';
const liveSamples = 640;

/// Directional authenticated controls and audio. Keys exist only for one call.
final class LiveCrypto {
  LiveCrypto(this.id, this.master, this.caller) {
    unhex(id);
    if (master.length != 32) {
      throw const FormatException('Clé vocale invalide.');
    }
  }
  final String id;
  final Uint8List master;
  final bool caller;
  Uint8List? nonce;
  int _controlSequence = 0, _audioSequence = 0;
  int _lastControl = -1, _lastAudio = -1;
  Future<SecretKey>? _tx, _rx;

  Future<Uint8List> control(
    int operation, {
    int turn = 0,
    int owner = 0,
  }) async {
    if ((nonce?.length != 16 && operation != 4) ||
        _controlSequence >= 0xffffffff) {
      throw StateError('Session vocale invalide.');
    }
    final body = Uint8List(43)..[0] = 12;
    body.setRange(1, 17, unhex(id));
    body[17] = operation;
    ByteData.sublistView(body)
      ..setUint32(18, _controlSequence++)
      ..setUint32(38, turn);
    body.setRange(22, 38, nonce ?? Uint8List(16));
    body[42] = owner;
    final mac = await _mac(body, caller);
    return Uint8List.fromList([...body, ...mac]);
  }

  Future<List<int>> _mac(List<int> body, bool fromCaller) async =>
      (await Hmac.sha256().calculateMac([
        ...utf8.encode(
          'NexoBluth/live/control/v1/${fromCaller ? 'caller' : 'callee'}',
        ),
        ...body,
      ], secretKey: SecretKey(master))).bytes;

  Future<({int operation, int turn, int owner})?> openControl(
    Uint8List bytes,
  ) async {
    if (bytes.length != 75 ||
        bytes[0] != 12 ||
        hex(bytes.sublist(1, 17)) != id ||
        bytes[42] > 2) {
      return null;
    }
    final seq = ByteData.sublistView(bytes).getUint32(18);
    if (seq <= _lastControl ||
        !constantBytesEqual(
          await _mac(bytes.sublist(0, 43), !caller),
          bytes.sublist(43),
        )) {
      return null;
    }
    final incomingNonce = Uint8List.sublistView(bytes, 22, 38);
    if (nonce == null) {
      // Only an authenticated accept/reject can bind the callee's fresh nonce.
      if (!caller || bytes[17] != 1 && bytes[17] != 4) return null;
      nonce = Uint8List.fromList(incomingNonce);
    } else if (!constantBytesEqual(nonce!, incomingNonce) &&
        !(bytes[17] == 4 && !caller && incomingNonce.every((v) => v == 0))) {
      return null;
    }
    _lastControl = seq;
    return (
      operation: bytes[17],
      turn: ByteData.sublistView(bytes).getUint32(38),
      owner: bytes[42],
    );
  }

  Future<SecretKey> _key(bool fromCaller) =>
      Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
        secretKey: SecretKey(master),
        nonce: nonce!,
        info: utf8.encode(
          'NexoBluth/live/audio/v1/$id/${fromCaller ? 'caller' : 'callee'}',
        ),
      );
  Uint8List _iv(int sequence) =>
      (ByteData(12)..setUint32(8, sequence)).buffer.asUint8List();
  Future<Uint8List> audio(Uint8List opus, int turn) async {
    if (nonce == null ||
        opus.isEmpty ||
        opus.length > 100 ||
        _audioSequence >= 0xffffffff) {
      throw const FormatException('Audio hors limites.');
    }
    final seq = _audioSequence++;
    final head = Uint8List(25)..[0] = 13;
    head.setRange(1, 17, unhex(id));
    ByteData.sublistView(head)
      ..setUint32(17, seq)
      ..setUint32(21, turn);
    final box = await AesGcm.with256bits().encrypt(
      opus,
      secretKey: await (_tx ??= _key(caller)),
      nonce: _iv(seq),
      aad: head,
    );
    return Uint8List.fromList([...head, ...box.cipherText, ...box.mac.bytes]);
  }

  Future<Uint8List?> openAudio(Uint8List bytes, int turn) async {
    if (nonce == null ||
        bytes.length < 42 ||
        bytes.length > 141 ||
        bytes[0] != 13 ||
        hex(bytes.sublist(1, 17)) != id) {
      return null;
    }
    final view = ByteData.sublistView(bytes),
        seq = ByteData.sublistView(bytes).getUint32(17);
    if (seq <= _lastAudio || view.getUint32(21) != turn) return null;
    try {
      final plain = await AesGcm.with256bits().decrypt(
        SecretBox(
          bytes.sublist(25, bytes.length - 16),
          nonce: _iv(seq),
          mac: Mac(bytes.sublist(bytes.length - 16)),
        ),
        secretKey: await (_rx ??= _key(!caller)),
        aad: bytes.sublist(0, 25),
      );
      _lastAudio = seq;
      return Uint8List.fromList(plain);
    } on SecretBoxAuthenticationError {
      return null;
    }
  }
}
