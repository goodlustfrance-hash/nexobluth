import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

Uint8List secureBytes(int length) {
  final random = Random.secure();
  return Uint8List.fromList(List.generate(length, (_) => random.nextInt(256)));
}

/// Public room identifier and a 256-bit secret shared out of band.
final class Invitation {
  Invitation._(this.room, this.secret);

  factory Invitation.create() => Invitation._(secureBytes(16), secureBytes(32));

  factory Invitation.parse(String input) {
    final text = input.trim();
    if (!RegExp(r'^NXB1-[A-Za-z0-9_-]{64}$').hasMatch(text)) {
      throw const FormatException(
        'Invitation invalide : copiez le code NXB1 complet.',
      );
    }
    final bytes = base64Url.decode(text.substring(5));
    return Invitation._(
      Uint8List.fromList(bytes.sublist(0, 16)),
      Uint8List.fromList(bytes.sublist(16)),
    );
  }

  final Uint8List room;
  final Uint8List secret;

  String get code => 'NXB1-${base64Url.encode([...room, ...secret])}';

  String get serviceUuid {
    final h = room.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
        '${h.substring(16, 20)}-${h.substring(20)}';
  }

  String get shortId => serviceUuid.substring(0, 8).toUpperCase();
}
