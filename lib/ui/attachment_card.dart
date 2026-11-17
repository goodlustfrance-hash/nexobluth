import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../files/attachment.dart';
import '../files/attachment_manager.dart';
import '../voice/audio_playback.dart';

Future<Directory> attachmentViewDirectory() async =>
    Directory('${(await getTemporaryDirectory()).path}/nexobluth_views');

/// Delete only app-created, id-named plaintext previews at the next cold launch.
Future<void> cleanAttachmentViews() async {
  final directory = await attachmentViewDirectory();
  if (!await directory.exists()) return;
  await for (final item in directory.list(followLinks: false)) {
    if (item is File &&
        RegExp(r'^[a-f0-9]{32}\.[a-z0-9]+$')
            .hasMatch(item.uri.pathSegments.last)) {
      await item.delete();
    }
  }
}

String attachmentStatus(Attachment a, bool connected) => switch (a.state) {
  FileState.offered =>
    a.mine
        ? (connected
              ? 'En attente d’acceptation'
              : 'En attente du contact à proximité')
        : 'Fichier proposé · acceptez pour le recevoir',
  FileState.active =>
    connected
        ? 'Transfert · ${(a.progress * 100).floor()} %'
        : 'Bluetooth coupé · reprise à la prochaine connexion',
  FileState.paused => 'En pause',
  FileState.complete =>
    a.mine
        ? 'Reçu et vérifié par le destinataire'
        : 'Reçu · intégrité vérifiée',
  FileState.declined => 'Fichier refusé',
  FileState.cancelled => 'Transfert arrêté',
  FileState.expired => 'Délai d’envoi expiré',
  FileState.failed => a.error ?? 'Transfert interrompu par une erreur',
  FileState.removed => 'Copie locale supprimée',
};

class AttachmentCard extends StatefulWidget {
  const AttachmentCard({
    super.key,
    required this.attachment,
    required this.manager,
  });
  final Attachment attachment;
  final AttachmentManager manager;
  @override
  State<AttachmentCard> createState() => _AttachmentCardState();
}

class _AttachmentCardState extends State<AttachmentCard> {
  bool _busy = false;
  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _open({bool save = false}) async {
    final allowed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(save ? 'Enregistrer une copie ?' : 'Ouvrir ce fichier ?'),
        content: const Text(
          'Une copie déchiffrée sera remise à l’application ou à l’emplacement choisi. Elle ne sera plus protégée par le coffre NexoBluth.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Continuer'),
          ),
        ],
      ),
    );
    if (allowed != true) return;
    final a = widget.attachment;
    final file = await widget.manager.export(
      a.id,
      await attachmentViewDirectory(),
    );
    if (save) {
      try {
        await FilePicker.saveFile(
          fileName: a.manifest.name,
          mimeType: a.manifest.mime,
          bytes: await file.readAsBytes(),
          dialogTitle: 'Enregistrer le fichier reçu',
        );
      } finally {
        if (await file.exists()) await file.delete();
      }
    } else {
      final result = await OpenFilex.open(file.path, type: a.manifest.mime);
      if (result.type != ResultType.done) {
        if (await file.exists()) await file.delete();
        throw StateError(
          'Aucune application disponible pour ouvrir ce fichier. Utilisez Enregistrer.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.attachment, m = widget.manager;
    final blocked = m.router.contacts[a.contactId]?.blocked != false;
    final time = DateTime.fromMillisecondsSinceEpoch(a.created * 1000)
        .toLocal();
    return Align(
      alignment: a.mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width.clamp(280, 700) * .84,
        ),
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: a.mine ? const Color(0xff20463e) : const Color(0xff142331),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  a.manifest.mime.startsWith('image/')
                      ? Icons.image_outlined
                      : a.manifest.mime.startsWith('video/')
                      ? Icons.movie_outlined
                      : a.manifest.mime.startsWith('audio/')
                      ? Icons.graphic_eq
                      : Icons.description_outlined,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    a.manifest.name,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '${fileSizeLabel(a.manifest.size)} · chiffré · Bluetooth direct',
              style: const TextStyle(fontSize: 11),
            ),
            const SizedBox(height: 8),
            if (a.manifest.mime.startsWith('audio/') && a.readable)
              ListenableBuilder(
                listenable: AudioPlayback.instance,
                builder: (context, _) {
                  final p = AudioPlayback.instance,
                      selected = AudioPlayback.instance.id == a.id;
                  String clock(Duration d) =>
                      '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextButton.icon(
                        onPressed: _busy || m.suspended || selected && p.loading
                            ? null
                            : () => _run(() => p.toggle(m, a)),
                        icon: Icon(
                          selected && p.playing
                              ? Icons.pause
                              : Icons.play_arrow,
                        ),
                        label: Text(
                          selected && p.loading
                              ? 'Déchiffrement…'
                              : selected && p.playing
                              ? 'Pause'
                              : 'Écouter le vocal',
                        ),
                      ),
                      if (selected)
                        Text(
                          '${clock(p.position)} / ${clock(p.duration)}',
                          style: const TextStyle(fontSize: 12),
                        ),
                      if (p.error != null && selected)
                        Text(p.error!, style: const TextStyle(fontSize: 11)),
                    ],
                  );
                },
              ),
            if (a.state == FileState.active || a.state == FileState.paused) ...[
              LinearProgressIndicator(value: a.progress),
              const SizedBox(height: 8),
            ],
            Text(
              attachmentStatus(a, m.connected(a)),
              style: const TextStyle(fontSize: 12),
            ),
            if (a.state == FileState.active &&
                a.blocks == a.manifest.chunks &&
                !a.received)
              const Text(
                'Vérification de l’intégrité…',
                style: TextStyle(fontSize: 12),
              ),
            if (_busy)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: LinearProgressIndicator(),
              ),
            Wrap(
              spacing: 4,
              runSpacing: 2,
              children: [
                if (!a.mine && a.state == FileState.offered) ...[
                  TextButton(
                    onPressed: _busy || blocked || !m.available
                        ? null
                        : () => _run(() => m.accept(a.id)),
                    child: const Text('Recevoir'),
                  ),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => _run(() => m.cancel(a.id, decline: true)),
                    child: const Text('Refuser'),
                  ),
                ],
                if (!a.terminal &&
                    (a.mine || a.state != FileState.offered)) ...[
                  TextButton(
                    onPressed: _busy || blocked || !m.available
                        ? null
                        : () => _run(
                            () => a.state == FileState.paused
                                ? m.resume(a.id)
                                : m.pause(a.id),
                          ),
                    child: Text(
                      a.state == FileState.paused ? 'Reprendre' : 'Pause',
                    ),
                  ),
                  TextButton(
                    onPressed: _busy ? null : () => _run(() => m.cancel(a.id)),
                    child: const Text('Arrêter'),
                  ),
                ],
                if (a.readable) ...[
                  if (!a.manifest.mime.startsWith('audio/'))
                    TextButton(
                      onPressed: _busy ? null : () => _run(_open),
                      child: const Text('Ouvrir'),
                    ),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => _run(() => _open(save: true)),
                    child: const Text('Enregistrer'),
                  ),
                ],
                if (a.terminal && a.state != FileState.removed)
                  TextButton(
                    onPressed: _busy ? null : () => _run(() => m.remove(a.id)),
                    child: const Text('Supprimer la copie'),
                  ),
              ],
            ),
            Text(
              '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}',
              style: const TextStyle(fontSize: 11, color: Color(0xffa6b8c5)),
            ),
          ],
        ),
      ),
    );
  }
}
