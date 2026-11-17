import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import '../core/invitation.dart';
import '../mesh/envelope.dart';

const fileChunkSize = 4096;
const maxAttachmentBytes = 25 * 1024 * 1024;
const maxAttachmentStorage = 200 * 1024 * 1024;

const attachmentTypes = <String, String>{
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'png': 'image/png',
  'webp': 'image/webp',
  'gif': 'image/gif',
  'heic': 'image/heic',
  'heif': 'image/heif',
  'pdf': 'application/pdf',
  'txt': 'text/plain',
  'csv': 'text/csv',
  'doc': 'application/msword',
  'docx':
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'xls': 'application/vnd.ms-excel',
  'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'ppt': 'application/vnd.ms-powerpoint',
  'pptx': 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  'odt': 'application/vnd.oasis.opendocument.text',
  'ods': 'application/vnd.oasis.opendocument.spreadsheet',
  'mp4': 'video/mp4',
  'mov': 'video/quicktime',
  'm4v': 'video/mp4',
  'webm': 'video/webm',
  '3gp': 'video/3gpp',
  'mkv': 'video/x-matroska',
  'm4a': 'audio/mp4',
  'aac': 'audio/aac',
  'mp3': 'audio/mpeg',
  'wav': 'audio/wav',
  'ogg': 'audio/ogg',
};

String safeAttachmentName(String input) {
  var name = input
      .split(RegExp(r'[/\\]'))
      .last
      .replaceAll(
        RegExp(r'[\x00-\x1f\x7f<>:"|?*\u202a-\u202e\u2066-\u2069]'),
        '_',
      )
      .trim();
  if (name.isEmpty ||
      name.startsWith('.') ||
      utf8.encode(name).length > 160 ||
      !attachmentTypes.containsKey(name.split('.').last.toLowerCase())) {
    throw const FormatException(
      'Choisissez une photo, un document, un audio ou une vidéo (nom de 160 octets maximum).',
    );
  }
  return name;
}

/// The manifest is sealed to one contact using a signed kind-3 envelope.
final class FileManifest {
  FileManifest({
    required this.name,
    required this.size,
    required this.digest,
    required this.key,
    required this.salt,
  }) {
    if (safeAttachmentName(name) != name ||
        size < 1 ||
        size > maxAttachmentBytes ||
        digest.length != 32 ||
        key.length != 32 ||
        salt.length != 16) {
      throw const FormatException('Fichier hors limites (25 Mo maximum).');
    }
  }
  final String name;
  final int size;
  final Uint8List digest, key, salt;
  int get chunks => (size + fileChunkSize - 1) ~/ fileChunkSize;
  int get encryptedSize => size + chunks * 28;
  String get extension => name.split('.').last.toLowerCase();
  String get mime => attachmentTypes[extension]!;
  int plainLength(int index) {
    if (index < 0 || index >= chunks) {
      throw RangeError.index(index, List.empty());
    }
    return index == chunks - 1 ? size - index * fileChunkSize : fileChunkSize;
  }

  Map<String, Object> toJson() => {
    'v': 1,
    'name': name,
    'size': size,
    'chunk': fileChunkSize,
    'sha256': base64Encode(digest),
    'key': base64Encode(key),
    'salt': base64Encode(salt),
  };
  factory FileManifest.fromJson(Map<String, dynamic> data) {
    if (data['v'] != 1 || data['chunk'] != fileChunkSize) {
      throw const FormatException('Format de fichier incompatible.');
    }
    return FileManifest(
      name: data['name'] as String,
      size: data['size'] as int,
      digest: base64Decode(data['sha256'] as String),
      key: base64Decode(data['key'] as String),
      salt: base64Decode(data['salt'] as String),
    );
  }
  late final Future<SecretKey> contentKey = _derive('content');
  late final Future<SecretKey> controlKey = _derive('control');
  Future<SecretKey> _derive(String purpose) =>
      Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
        secretKey: SecretKey(key),
        nonce: salt,
        info: utf8.encode('NexoBluth/files/v1/$purpose'),
      );
  Uint8List _aad(int index) => Uint8List.fromList([
    ...utf8.encode('NexoBluth/file-block/v1'),
    ...salt,
    ...((ByteData(8)
          ..setUint32(0, size)
          ..setUint32(4, index))
        .buffer
        .asUint8List()),
  ]);
  Future<Uint8List> encrypt(int index, List<int> plain) async {
    if (plain.length != plainLength(index)) {
      throw const FormatException('Bloc incomplet.');
    }
    final box = await AesGcm.with256bits().encrypt(
      plain,
      secretKey: await contentKey,
      nonce: secureBytes(12),
      aad: _aad(index),
    );
    return Uint8List.fromList(box.concatenation());
  }

  Future<Uint8List> decrypt(int index, List<int> encrypted) async {
    if (encrypted.length != plainLength(index) + 28) {
      throw const FormatException('Bloc invalide.');
    }
    return Uint8List.fromList(
      await AesGcm.with256bits().decrypt(
        SecretBox.fromConcatenation(encrypted, nonceLength: 12, macLength: 16),
        secretKey: await contentKey,
        aad: _aad(index),
      ),
    );
  }
}

enum FileState {
  offered,
  active,
  paused,
  complete,
  declined,
  cancelled,
  expired,
  failed,
  removed,
}

final class Attachment {
  Attachment(
    this.envelope,
    this.manifest,
    this.mine, {
    this.state = FileState.offered,
    this.blocks = 0,
  });
  final Envelope envelope;
  final FileManifest manifest;
  final bool mine;
  FileState state;
  int blocks;
  bool received = false;
  String? error;
  String get id => envelope.id;
  String get contactId => mine ? envelope.to : envelope.sender.id;
  int get created => envelope.created;
  bool get terminal =>
      ![FileState.offered, FileState.active, FileState.paused].contains(state);
  bool get readable =>
      state != FileState.removed && (mine || state == FileState.complete);
  double get progress => (blocks / manifest.chunks).clamp(0, 1);
  Map<String, Object?> toJson() => {
    'wire': base64Encode(envelope.bytes),
    'manifest': manifest.toJson(),
    'state': state.name,
    'blocks': blocks,
    'error': error,
    'received': received,
  };
}

bool constantBytesEqual(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var delta = 0;
  for (var i = 0; i < a.length; i++) {
    delta |= a[i] ^ b[i];
  }
  return delta == 0;
}

String fileSizeLabel(int bytes) => bytes < 1024 * 1024
    ? '${(bytes / 1024).toStringAsFixed(1)} Ko'
    : '${(bytes / (1024 * 1024)).toStringAsFixed(1)} Mo';
