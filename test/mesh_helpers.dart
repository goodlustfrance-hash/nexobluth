import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:nexobluth/mesh/mesh_link.dart';
import 'package:nexobluth/core/framing.dart';
import 'package:nexobluth/storage/vault.dart';

final class MemoryStore implements StateStore {
  Map<String, dynamic>? data;
  bool fail = false;
  int commits = 0;
  @override
  Future<Map<String, dynamic>?> load() async => data == null
      ? null
      : jsonDecode(jsonEncode(data)) as Map<String, dynamic>;
  @override
  Future<void> save(Map<String, Object?> state) async {
    if (fail) throw StateError('Disk full');
    data = jsonDecode(jsonEncode(state)) as Map<String, dynamic>;
    commits++;
  }
}

final class MemoryLink implements MeshLink {
  MemoryLink(this.id, {this.bearer = Bearer.bluetooth});
  final String id;
  final Bearer bearer;
  final neighbors = <String, MemoryLink>{};
  final sent = <Uint8List>[];
  final incoming = StreamController<MeshArrival>.broadcast();
  final changed = StreamController<void>.broadcast();
  int _sequence = 0;
  @override
  List<MeshPeer> get peers =>
      neighbors.values.map((n) => MeshPeer(n.id, n.id, n.bearer)).toList();
  @override
  Stream<MeshArrival> get arrivals => incoming.stream;
  @override
  Stream<void> get changes => changed.stream;
  void connect(MemoryLink other) {
    neighbors[other.id] = other;
    other.neighbors[id] = this;
    changed.add(null);
    other.changed.add(null);
  }

  void disconnect(MemoryLink other) {
    neighbors.remove(other.id);
    other.neighbors.remove(id);
    changed.add(null);
    other.changed.add(null);
  }

  @override
  Future<void> send(String peerId, Uint8List bytes) async {
    final remote = neighbors[peerId];
    if (remote == null) throw StateError('Link down');
    sent.add(Uint8List.fromList(bytes));
    final assembler = Reassembler();
    for (final frame in Framing.split(bytes, _sequence++, 20).reversed) {
      final decoded = assembler.add(frame);
      if (decoded != null) {
        remote.incoming.add(MeshArrival(MeshPeer(id, id, bearer), decoded));
      }
    }
  }

  Future<void> close() async {
    for (final n in neighbors.values.toList()) {
      disconnect(n);
    }
    await incoming.close();
    await changed.close();
  }
}

Future<void> eventually(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 8));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      throw StateError('Condition not reached');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}
