import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexobluth/lora/meshtastic_wire.dart';

Uint8List wire(List<int> bytes) => Uint8List.fromList(bytes);

void main() {
  test(
    'ToRadio uses official field numbers, private app and no MQTT consent',
    () {
      expect(MeshtasticWire.requestConfig(123), [0x18, 123]);
      final packet = Proto.decode(
        MeshtasticWire.transmit(
          wire([42, 43]),
          channel: 2,
          packetId: 0x12345678,
        ),
      ).nested(1);
      expect(packet.number(2), 0xffffffff);
      expect(packet.number(3), 2);
      expect(packet.number(6), 0x12345678);
      expect(packet.number(9), 3);
      final data = packet.nested(4);
      expect(data.number(1), 256);
      expect(data.bytes(2), [42, 43]);
      expect(data.has(9), isTrue);
      expect(data.number(9), 0);
      expect(() => Proto.decode(wire([0x12, 99, 1])), throwsFormatException);
      expect(() => Proto.decode(wire([0])), throwsFormatException);
      expect(
        () => MeshtasticWire.transmit(Uint8List(201), channel: 0, packetId: 1),
        throwsFormatException,
      );
    },
  );
  test(
    'Known protobuf fixture handles unknown fields and fixed32 little endian',
    () {
      // FromRadio.packet.from = 0x12345678, unknown top-level varint field 20.
      final from = Proto.decode(
        wire([0x12, 5, 0x0d, 0x78, 0x56, 0x34, 0x12, 0xa0, 1, 7]),
      );
      expect(from.nested(2).number(1), 0x12345678);
      expect(from.number(20), 7);
    },
  );
  test(
    'Configuration gate refuses unknown, MQTT enabled and bridged channels',
    () {
      final c = RadioConfiguration(123, 1);
      void read(List<int> bytes) => c.read(Proto.decode(wire(bytes)));
      expect(c.safe, isFalse);
      read(Proto.integer(7, 999));
      expect(c.completed, isFalse);
      read(Proto.integer(7, 123));
      expect(c.safe, isFalse);
      read(Proto.blob(3, Proto.integer(1, 42)));
      read(Proto.blob(9, Proto.blob(1, Proto.integer(1, 0))));
      read(
        Proto.blob(10, [
          ...Proto.integer(1, 1),
          ...Proto.integer(3, 2),
          ...Proto.blob(2, []),
        ]),
      );
      expect(c.safe, isTrue);
      read(Proto.blob(9, Proto.blob(1, Proto.integer(1, 1))));
      expect(c.safe, isFalse);
      read(Proto.blob(9, Proto.blob(1, [])));
      read(
        Proto.blob(10, [
          ...Proto.integer(1, 1),
          ...Proto.integer(3, 2),
          ...Proto.blob(2, Proto.integer(5, 1)),
        ]),
      );
      expect(c.safe, isFalse);
    },
  );
  test(
    'LoRa fragments reassemble out of order; source isolation and expiry',
    () {
      final packet = wire(List.generate(602, (i) => i % 251));
      final frames = LoRaFraming.split(packet);
      expect(frames, hasLength(4));
      expect(frames.every((e) => e.length <= 194), isTrue);
      final r = LoRaFraming();
      expect(r.add(1, frames[3]), isNull);
      expect(r.add(1, frames[3]), isNull);
      expect(r.add(2, frames[0]), isNull);
      expect(r.add(1, frames[2]), isNull);
      expect(r.add(1, frames[1]), isNull);
      expect(r.add(1, frames[0]), packet);
      final start = DateTime.utc(2026);
      final expired = LoRaFraming();
      expired.add(1, frames[0], now: start);
      Uint8List? result;
      for (final f in frames.skip(1)) {
        result = expired.add(1, f, now: start.add(const Duration(minutes: 11)));
      }
      expect(result, isNull);
      expect(() => LoRaFraming.split(Uint8List(603)), throwsFormatException);
    },
  );
}
