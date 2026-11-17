import 'dart:typed_data';

abstract interface class ChatLink {
  Stream<Uint8List> get packets;
  Future<void> send(Uint8List packet);
}
