import 'dart:typed_data';

enum Bearer { bluetooth, lora }

final class MeshPeer {
  const MeshPeer(this.id, this.label, this.bearer);
  final String id;
  final String label;
  final Bearer bearer;
}

final class MeshArrival {
  MeshArrival(this.peer, this.bytes);
  final MeshPeer peer;
  final Uint8List bytes;
}

abstract interface class MeshLink {
  List<MeshPeer> get peers;
  Stream<MeshArrival> get arrivals;
  Stream<void> get changes;
  Future<void> send(String peerId, Uint8List bytes);
}
