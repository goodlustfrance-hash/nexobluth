import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../files/attachment_manager.dart';
import '../voice/audio_playback.dart';
import '../voice/live_controller.dart';
import '../voice/voice_note.dart';

class HoldToTalk extends StatefulWidget {
  const HoldToTalk({
    super.key,
    required this.enabled,
    required this.active,
    required this.label,
    required this.onPress,
    required this.onRelease,
    required this.onCancel,
  });
  final bool enabled, active;
  final String label;
  final Future<void> Function() onPress, onRelease, onCancel;
  @override
  State<HoldToTalk> createState() => _HoldToTalkState();
}

class _HoldToTalkState extends State<HoldToTalk> {
  int? _pointer;
  double _x = 0;
  void _run(Future<void> Function() action) {
    unawaited(
      action().catchError((Object e) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text('$e')));
        }
      }),
    );
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: widget.label,
    enabled: widget.enabled,
    onTap: widget.enabled
        ? () => _run(widget.active ? widget.onRelease : widget.onPress)
        : null,
    child: Listener(
      onPointerDown: (e) {
        if (!widget.enabled || _pointer != null) return;
        _pointer = e.pointer;
        _x = e.position.dx;
        _run(widget.onPress);
      },
      onPointerUp: (e) {
        if (_pointer == e.pointer) {
          _pointer = null;
          _run(widget.onRelease);
        }
      },
      onPointerCancel: (e) {
        if (_pointer == e.pointer) {
          _pointer = null;
          _run(widget.onCancel);
        }
      },
      onPointerMove: (e) {
        if (_pointer == e.pointer && e.position.dx < _x - 80) {
          _pointer = null;
          _run(widget.onCancel);
        }
      },
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        decoration: BoxDecoration(
          color: widget.active
              ? const Color(0xffa13740)
              : widget.enabled
              ? const Color(0xff24574a)
              : const Color(0xff26333d),
          borderRadius: BorderRadius.circular(24),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(widget.active ? Icons.mic : Icons.mic_none, size: 36),
            const SizedBox(height: 8),
            Text(widget.label, textAlign: TextAlign.center),
          ],
        ),
      ),
    ),
  );
}

class VoiceNoteSheet extends StatefulWidget {
  const VoiceNoteSheet({
    super.key,
    required this.files,
    required this.contactId,
  });
  final AttachmentManager files;
  final String contactId;
  @override
  State<VoiceNoteSheet> createState() => _VoiceNoteSheetState();
}

class _VoiceNoteSheetState extends State<VoiceNoteSheet>
    with WidgetsBindingObserver {
  VoiceNote? _note;
  bool _permission = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_init());
  }

  Future<void> _init() async {
    try {
      final dir = await voiceCache();
      if (!mounted) return;
      final note = _note = VoiceNote(NativeNoteRecorder(), dir, (file) async {
        final timestamp = DateTime.now()
            .toIso8601String()
            .replaceAll(':', '-')
            .split('.')
            .first;
        await widget.files.sendFile(
          widget.contactId,
          'Vocal $timestamp.m4a',
          await file.length(),
          file.openRead(),
        );
      });
      note.addListener(_changed);
      _permission = await note.recorder.permission();
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) unawaited(_note?.cancel());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final n = _note;
    if (n != null) {
      n.removeListener(_changed);
      unawaited(n.shutdown().whenComplete(n.dispose));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final note = _note;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Message vocal',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            const Text(
              'Maintenez pour enregistrer, relâchez pour chiffrer et envoyer. Glissez vers la gauche pour annuler. 60 secondes maximum.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            if (note != null && !_permission)
              FilledButton.icon(
                icon: const Icon(Icons.mic),
                label: const Text('Autoriser le microphone'),
                onPressed: () async {
                  final allowed = await note.enableMicrophone();
                  if (mounted) {
                    setState(() {
                      _permission = allowed;
                      _error = allowed ? null : 'Microphone refusé. Autorisez-le dans les réglages Android/iOS.';
                    });
                  }
                },
              ),
            if (note != null && _permission) ...[
              HoldToTalk(
                enabled: note.state != NoteState.sending,
                active: note.held,
                label: note.state == NoteState.sending
                    ? 'Chiffrement et préparation…'
                    : note.held
                    ? 'Parlez… ${note.elapsed.inSeconds} / 60 s'
                    : 'Maintenir pour enregistrer',
                onPress: note.press,
                onRelease: note.release,
                onCancel: note.cancel,
              ),
              if (note.sent > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    '${note.sent} vocal(s) préparé(s). Le contact devra accepter sa réception.',
                  ),
                ),
            ],
            if (_error != null || note?.error != null)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(_error ?? note!.error!),
              ),
            const SizedBox(height: 10),
            const Text(
              'La transmission attend la prochaine connexion Bluetooth directe. Le vocal reste chiffré dans NexoBluth.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12),
            ),
            TextButton(
              onPressed: note?.state == NoteState.sending
                  ? null
                  : () => Navigator.pop(context),
              child: const Text('Fermer'),
            ),
          ],
        ),
      ),
    );
  }
}

class LiveVoiceSheet extends StatefulWidget {
  const LiveVoiceSheet({super.key, required this.controller});
  final LiveController controller;
  @override
  State<LiveVoiceSheet> createState() => _LiveVoiceSheetState();
}

class _LiveVoiceSheetState extends State<LiveVoiceSheet> {
  bool _permission = false;
  @override
  void initState() {
    super.initState();
    unawaited(
      widget.controller.audio
          .permission()
          .then((v) {
            if (mounted) setState(() => _permission = v);
          })
          .catchError((Object _) {}),
    );
  }

  @override
  void dispose() {
    unawaited(widget.controller.release());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) {
      final v = widget.controller, s = v.session;
      final name = s == null
          ? ''
          : v.router.contacts[s.contactId]?.name ?? 'Contact';
      final ready = s?.state == LiveState.active;
      final remote = s != null && s.owner != 0 && s.owner != s.me;
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Talkie-walkie en direct',
                style: TextStyle(fontSize: 23, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 10),
              Text(name, style: const TextStyle(fontSize: 18)),
              const SizedBox(height: 12),
              Text(
                s == null
                    ? 'Aucun direct en cours.'
                    : switch (s.state) {
                        LiveState.outgoing =>
                          'Invitation envoyée. Attente de l’acceptation…',
                        LiveState.incoming => 'Votre contact souhaite parler en direct. Accepter autorise sa voix sur le haut-parleur.',
                        LiveState.connecting => 'Ouverture du canal chiffré…',
                        LiveState.active =>
                          remote
                              ? '$name parle…'
                              : v.microphone
                              ? 'Votre microphone est ouvert.'
                              : 'Canal prêt · chacun parle à son tour.',
                      },
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              if (s?.state == LiveState.incoming)
                FilledButton(
                  onPressed: v.accept,
                  child: const Text('Accepter le direct'),
                ),
              if (ready && !_permission)
                FilledButton.icon(
                  icon: const Icon(Icons.mic),
                  label: const Text('Activer mon micro'),
                  onPressed: () async {
                    final allowed = await v.enableMicrophone();
                    if (mounted) setState(() => _permission = allowed);
                  },
                ),
              if (ready && _permission)
                HoldToTalk(
                  enabled: !remote || v.held,
                  active: v.held,
                  label: remote
                      ? 'Le contact parle'
                      : v.held
                      ? 'Relâcher pour écouter'
                      : 'Maintenir pour parler',
                  onPress: v.press,
                  onRelease: v.release,
                  onCancel: v.release,
                ),
              const SizedBox(height: 12),
              const Text(
                'Bluetooth direct · voix chiffrée et non enregistrée\n30 s par prise de parole · session de 15 min maximum\nGardez les deux applications ouvertes. Le débit et les coupures dépendent de la liaison.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12),
              ),
              if (v.dropped > 10)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'Liaison lente : des fragments vocaux ont été écartés. Rapprochez les téléphones ou utilisez un message vocal.',
                    textAlign: TextAlign.center,
                  ),
                ),
              if (v.error != null)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(v.error!, textAlign: TextAlign.center),
                ),
              if (s != null)
                TextButton(
                  onPressed: () async {
                    await v.end();
                    if (context.mounted) Navigator.pop(context);
                  },
                  child: Text(
                    s.state == LiveState.incoming
                        ? 'Refuser'
                        : 'Terminer le direct',
                  ),
                ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Revenir à la conversation'),
              ),
            ],
          ),
        ),
      );
    },
  );
}

Future<void> showLiveVoice(BuildContext context, LiveController controller) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => LiveVoiceSheet(controller: controller),
    );
