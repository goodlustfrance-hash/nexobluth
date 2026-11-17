import 'dart:math';
import 'dart:typed_data';

/// Framing works even with the default ATT MTU of 23 (20 payload bytes).
abstract final class Framing {
  static const headerSize = 10;
  static const maxPacketSize = 8192;

  static List<Uint8List> split(Uint8List packet, int packetId, int mtuPayload) {
    if (packet.isEmpty || packet.length > maxPacketSize || mtuPayload < 20) {
      throw const FormatException('Paquet BLE trop grand ou MTU invalide.');
    }
    final capacity = min(mtuPayload, 512) - headerSize;
    final count = (packet.length / capacity).ceil();
    return List.generate(count, (index) {
      final start = index * capacity;
      final body = packet.sublist(start, min(start + capacity, packet.length));
      final bytes = Uint8List(headerSize + body.length);
      final header = ByteData.sublistView(bytes);
      bytes[0] = 0x4e;
      bytes[1] = 1;
      header.setUint32(2, packetId);
      header.setUint16(6, index);
      header.setUint16(8, count);
      bytes.setRange(headerSize, bytes.length, body);
      return bytes;
    });
  }
}

final class _Assembly {
  _Assembly(this.count, this.created) : lastSeen = created;
  final int count;
  final DateTime created;
  DateTime lastSeen;
  final Map<int, Uint8List> parts = {};
  int size = 0;
}

final class Reassembler {
  final Map<int, _Assembly> _pending = {};

  void clear() => _pending.clear();

  Uint8List? add(Uint8List frame, {DateTime? now}) {
    final time = now ?? DateTime.now();
    _pending.removeWhere(
      (_, a) =>
          time.difference(a.lastSeen).inSeconds >= 15 ||
          time.difference(a.created).inSeconds >= 120,
    );
    if (frame.length <= Framing.headerSize ||
        frame.length > 512 ||
        frame[0] != 0x4e ||
        frame[1] != 1) {
      throw const FormatException('Trame BLE invalide.');
    }
    final h = ByteData.sublistView(frame);
    final id = h.getUint32(2);
    final index = h.getUint16(6);
    final count = h.getUint16(8);
    if (count < 1 || count > 820 || index >= count) {
      throw const FormatException('Index de fragment invalide.');
    }
    if (!_pending.containsKey(id) && _pending.length >= 4) {
      throw const FormatException('Trop de paquets BLE incomplets.');
    }
    final a = _pending.putIfAbsent(id, () => _Assembly(count, time));
    if (a.count != count) {
      _pending.remove(id);
      throw const FormatException('Fragments incohérents.');
    }
    final body = Uint8List.fromList(frame.sublist(Framing.headerSize));
    final previous = a.parts[index];
    if (previous != null) {
      if (previous.length != body.length ||
          List.generate(
            body.length,
            (i) => previous[i] == body[i],
          ).contains(false)) {
        _pending.remove(id);
        throw const FormatException('Fragment dupliqué différent.');
      }
      return null;
    }
    a.parts[index] = body;
    a.lastSeen = time;
    a.size += body.length;
    if (a.size > Framing.maxPacketSize) {
      _pending.remove(id);
      throw const FormatException('Paquet BLE trop grand.');
    }
    if (a.parts.length != count) return null;
    _pending.remove(id);
    final result = BytesBuilder(copy: false);
    for (var i = 0; i < count; i++) {
      result.add(a.parts[i]!);
    }
    return result.takeBytes();
  }
}
