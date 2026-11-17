import 'dart:math';
import 'dart:typed_data';

import '../core/invitation.dart';
import '../mesh/identity.dart';

/// Minimal bounded protobuf wire codec for the documented Meshtastic PhoneAPI.
/// Unknown fields are skipped; no generated firmware code or secrets are logged.
final class Proto {
  Proto(this.fields);
  final Map<int, Object> fields;
  int number(int field) => fields[field] is int ? fields[field] as int : 0;
  Uint8List bytes(int field) =>
      fields[field] is Uint8List ? fields[field] as Uint8List : Uint8List(0);
  bool has(int field) => fields.containsKey(field);
  Proto nested(int field) => Proto.decode(bytes(field));

  static Proto decode(Uint8List data) {
    if (data.length > 4096) throw const FormatException('Protobuf trop grand.');
    var offset = 0;
    int varint() {
      var value = 0;
      for (var shift = 0; shift < 64; shift += 7) {
        if (offset >= data.length) {
          throw const FormatException('Varint tronqué.');
        }
        final b = data[offset++];
        if (shift == 63 && b > 1) {
          throw const FormatException('Varint débordant.');
        }
        value |= (b & 127) << shift;
        if (b < 128) return value;
      }
      throw const FormatException('Varint invalide.');
    }

    void require(int length) {
      if (length < 0 || offset + length > data.length) {
        throw const FormatException('Protobuf tronqué.');
      }
    }

    final fields = <int, Object>{};
    while (offset < data.length) {
      final key = varint(), field = key >> 3;
      if (field <= 0) throw const FormatException('Champ protobuf invalide.');
      switch (key & 7) {
        case 0:
          fields[field] = varint();
        case 1:
          require(8);
          offset += 8;
        case 2:
          final length = varint();
          require(length);
          fields[field] = Uint8List.fromList(
            data.sublist(offset, offset + length),
          );
          offset += length;
        case 5:
          require(4);
          fields[field] = ByteData.sublistView(data)
              .getUint32(offset, Endian.little);
          offset += 4;
        default:
          throw const FormatException('Type protobuf non pris en charge.');
      }
    }
    return Proto(fields);
  }

  static List<int> varint(int value) {
    if (value < 0) throw ArgumentError.value(value);
    final bytes = <int>[];
    while (value > 127) {
      bytes.add((value & 127) | 128);
      value >>= 7;
    }
    return [...bytes, value];
  }

  static List<int> integer(int field, int value) => [
    ...varint(field << 3),
    ...varint(value),
  ];
  static List<int> blob(int field, List<int> bytes) => [
    ...varint((field << 3) | 2),
    ...varint(bytes.length),
    ...bytes,
  ];
  static List<int> fixed(int field, int value) => [
    ...varint((field << 3) | 5),
    ...((ByteData(4)..setUint32(0, value, Endian.little)).buffer.asUint8List()),
  ];
}

abstract final class MeshtasticWire {
  static const service = '6ba1b218-15a8-461f-9fa8-5dcae273eafd';
  static const fromRadio = '2c55e69e-4993-11ed-b878-0242ac120002';
  static const toRadio = 'f75c76d2-129e-4dad-a1dd-7866124401e7';
  static const fromNum = 'ed9da18c-a800-4f66-a670-aa7547e34453';
  static Uint8List requestConfig(int nonce) =>
      Uint8List.fromList(Proto.integer(3, nonce));

  static Uint8List transmit(
    Uint8List payload, {
    required int channel,
    required int packetId,
  }) {
    if (payload.length > 200 || channel < 0 || channel > 7) {
      throw const FormatException('Paquet LoRa trop grand.');
    }
    final data = [
      ...Proto.integer(1, 256),
      ...Proto.blob(2, payload),
      ...Proto.integer(9, 0),
    ]; // Explicitly no consent to MQTT uplink.
    final mesh = [
      ...Proto.fixed(2, 0xffffffff),
      ...Proto.integer(3, channel),
      ...Proto.blob(4, data),
      ...Proto.fixed(6, packetId),
      ...Proto.integer(9, 3),
    ];
    return Uint8List.fromList(Proto.blob(1, mesh));
  }
}

final class _RadioAssembly {
  _RadioAssembly(this.count, this.created);
  final int count;
  final DateTime created;
  final Map<int, Uint8List> pieces = {};
}

final class LoRaFraming {
  final Map<String, _RadioAssembly> _buffers = {};
  static List<Uint8List> split(Uint8List packet) {
    if (packet.isEmpty || packet.length > 602) {
      throw const FormatException('Enveloppe trop volumineuse pour LoRa.');
    }
    final id = secureBytes(8);
    final count = (packet.length / 180).ceil();
    return List.generate(
      count,
      (i) => Uint8List.fromList([
        78,
        88,
        76,
        2,
        ...id,
        i,
        count,
        ...packet.sublist(i * 180, min((i + 1) * 180, packet.length)),
      ]),
    );
  }

  Uint8List? add(int source, Uint8List frame, {DateTime? now}) {
    final time = now ?? DateTime.now();
    _buffers.removeWhere(
      (_, b) => time.difference(b.created) > const Duration(minutes: 10),
    );
    if (frame.length < 15 ||
        frame.length > 194 ||
        frame[0] != 78 ||
        frame[1] != 88 ||
        frame[2] != 76 ||
        frame[3] != 2 ||
        frame[13] < 1 ||
        frame[13] > 4 ||
        frame[12] >= frame[13]) {
      return null;
    }
    final key = '$source:${hex(frame.sublist(4, 12))}';
    if (!_buffers.containsKey(key) && _buffers.length >= 16) return null;
    final buffer = _buffers.putIfAbsent(
      key,
      () => _RadioAssembly(frame[13], time),
    );
    if (buffer.count != frame[13]) {
      _buffers.remove(key);
      return null;
    }
    buffer.pieces[frame[12]] = Uint8List.fromList(frame.sublist(14));
    if (buffer.pieces.length != buffer.count) return null;
    _buffers.remove(key);
    final packet = Uint8List.fromList([
      for (var i = 0; i < buffer.count; i++) ...buffer.pieces[i]!,
    ]);
    return packet.length <= 602 ? packet : null;
  }
}

/// Refuses to transmit until local radio config is fully read and MQTT is off.
final class RadioConfiguration {
  RadioConfiguration(this.nonce, this.channel);
  final int nonce, channel;
  bool completed = false,
      mqttSeen = false,
      mqtt = true,
      channelSeen = false,
      bridged = true;
  int? ownNode;
  bool get safe =>
      completed &&
      mqttSeen &&
      !mqtt &&
      channelSeen &&
      !bridged &&
      ownNode != null;

  void read(Proto fromRadio) {
    if (fromRadio.has(3)) ownNode = fromRadio.nested(3).number(1);
    if (fromRadio.has(9) && fromRadio.nested(9).has(1)) {
      mqttSeen = true;
      mqtt = fromRadio.nested(9).nested(1).number(1) != 0;
    }
    if (fromRadio.has(10)) {
      final ch = fromRadio.nested(10);
      if (ch.number(1) == channel) {
        channelSeen = ch.number(3) != 0;
        final settings = ch.nested(2);
        bridged = settings.number(5) != 0 || settings.number(6) != 0;
      }
    }
    if (fromRadio.number(7) == nonce) completed = true;
  }
}
