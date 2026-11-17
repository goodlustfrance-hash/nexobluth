import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../ble/mesh_network.dart';
import '../mesh/identity.dart';
import '../mesh/mesh_link.dart';
import '../mesh/router.dart';
import '../storage/vault.dart';
import '../files/attachment.dart';
import '../files/attachment_manager.dart';
import '../files/blob_store.dart';
import 'attachment_card.dart';
import 'voice_controls.dart';
import '../voice/audio_playback.dart';
import '../voice/live_audio.dart';
import '../voice/live_controller.dart';
import 'invitation_scanner.dart';

const _mint = Color(0xff8aefcf);
const _muted = Color(0xffa6b8c5);

String messageStatus(MessageState state) => switch (state) {
  MessageState.waiting => 'En attente d’un passage',
  MessageState.relayed => 'Copié chez un voisin',
  MessageState.radio => 'Transmis au boîtier LoRa',
  MessageState.delivered => 'Reçu par le destinataire',
  MessageState.expired => 'Expiré ou envoi arrêté',
};

void _notice(BuildContext context, Object error) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
}

class MeshHome extends StatefulWidget {
  const MeshHome({super.key, this.router});
  final MeshRouter? router;
  @override
  State<MeshHome> createState() => _MeshHomeState();
}

class _MeshHomeState extends State<MeshHome> with WidgetsBindingObserver {
  MeshRouter? _router;
  MeshNetwork? _network;
  AttachmentManager? _files;
  LiveController? _live;
  bool _voiceBusy = false;
  String? _loadError;
  String? _fileError;
  int _tab = 0, _channel = 0;
  bool _wanted = false, _foreground = true;
  Future<void> _networkWork = Future.value();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_open());
  }

  Future<void> _open() async {
    try {
      final vault = widget.router == null ? await EncryptedVault.open() : null;
      final r = widget.router ?? await MeshRouter.open(vault!);
      AttachmentManager? files;
      if (vault != null) {
        try {
          await cleanAttachmentViews();
          await cleanVoiceCache();
          files = await AttachmentManager.open(
            r,
            EncryptedVault(
              Directory('${vault.directory.path}/files'),
              vault.key,
              domain: 'NexoBluth/files/state/v1',
            ),
            BlobStore(Directory('${vault.directory.path}/files/blobs')),
          );
        } catch (e) {
          _fileError =
              'Pièces jointes indisponibles : $e. Les textes restent accessibles.';
        }
      }
      if (!mounted) {
        files?.dispose();
        if (widget.router == null) r.dispose();
        return;
      }
      final n = MeshNetwork(r.identity.contact.id);
      _router = r;
      _files = files;
      _network = n;
      files?.addListener(_changed);
      files?.attach(n);
      r.addListener(_changed);
      n.addListener(_changed);
      r.attach(n);
      _live = LiveController(r, n, NativeLiveAudio())
        ..addListener(_voiceChanged);
      setState(() {});
    } catch (e) {
      if (mounted) setState(() => _loadError = '$e');
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _voiceChanged() {
    final busy = _live?.busy == true;
    _files?.suspendForVoice(busy);
    if (busy && !_voiceBusy) unawaited(AudioPlayback.instance.stop());
    _voiceBusy = busy;
    _changed();
  }

  Future<void> _applyNetwork() {
    final next = _networkWork.then((_) async {
      if (!mounted) return;
      if (_wanted && _foreground) {
        await _network?.start();
      } else {
        await _network?.stop();
      }
    });
    _networkWork = next.catchError((Object e) {
      if (mounted) _notice(context, e);
    });
    return _networkWork;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _foreground = false;
      unawaited(_live?.end());
      unawaited(AudioPlayback.instance.stop());
      unawaited(_applyNetwork());
    } else if (state == AppLifecycleState.resumed) {
      _foreground = true;
      unawaited(_applyNetwork());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _router?.removeListener(_changed);
    _network?.removeListener(_changed);
    final live = _live;
    live?.removeListener(_voiceChanged);
    if (live != null) unawaited(live.shutdown().whenComplete(live.dispose));
    unawaited(AudioPlayback.instance.stop());
    final files = _files;
    files?.removeListener(_changed);
    if (files != null) {
      unawaited(files.shutdown().whenComplete(files.dispose));
    }
    _network?.dispose();
    final r = _router;
    if (r != null) {
      unawaited(
        r.shutdown().catchError((Object _) {}).whenComplete(() {
          if (widget.router == null) r.dispose();
        }),
      );
    }
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      if (mounted) _notice(context, e);
    }
  }

  Future<void> _import({bool scan = false}) async {
    String? code;
    if (scan) {
      code = await Navigator.push<String>(
        context,
        MaterialPageRoute(
          builder: (_) => const InvitationScanner(contactMode: true),
        ),
      );
    } else {
      code = await _input(context, 'Ajouter un contact', 'Code public NX2…');
    }
    if (code == null || !mounted) return;
    await _run(() async {
      final contact = await Contact.parse(code!);
      if (!mounted) return;
      final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(contact.name.isEmpty ? 'Nouveau contact' : contact.name),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Comparez cette empreinte avec celle affichée sur le téléphone de votre contact, en personne ou par un moyen de confiance.',
                ),
                const SizedBox(height: 16),
                SelectableText(
                  contact.fingerprint,
                  style: const TextStyle(fontFamily: 'monospace', color: _mint),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Votre contact doit aussi ajouter votre carte pour recevoir vos messages. Le nom seul ne prouve pas son identité.',
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Empreinte vérifiée'),
            ),
          ],
        ),
      );
      if (accepted == true) await _router!.addContact(contact);
    });
  }

  @override
  Widget build(BuildContext context) {
    final r = _router, n = _network;
    if (r == null || n == null) {
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: _loadError == null
                  ? const CircularProgressIndicator()
                  : SelectableText(
                      'Impossible d’ouvrir le coffre. Vos fichiers sont conservés.\n\n$_loadError',
                    ),
            ),
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.hub_outlined, color: _mint),
            SizedBox(width: 10),
            Text('NexoBluth'),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Ma carte de contact',
            onPressed: () => showContactCard(context, r.identity.contact),
            icon: const Icon(Icons.qr_code_2),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              key: ValueKey(_tab),
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              children: [
                if (_live?.session != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: FilledButton.icon(
                      onPressed: () => showLiveVoice(context, _live!),
                      icon: const Icon(Icons.settings_voice),
                      label: Text(
                        _live!.session!.state == LiveState.incoming
                            ? 'Invitation talkie-walkie'
                            : 'Ouvrir le talkie-walkie',
                      ),
                    ),
                  ),
                if (r.error != null || n.error != null)
                  _Panel(
                    child: Text(
                      r.error ?? n.error!,
                      style: const TextStyle(color: Color(0xffffb4ab)),
                    ),
                  ),
                ...switch (_tab) {
                  0 => _conversations(r, n),
                  1 => _connections(r, n),
                  _ => _settings(r),
                },
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (value) => setState(() => _tab = value),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.chat_bubble_outline),
            selectedIcon: Icon(Icons.chat_bubble),
            label: 'Messages',
          ),
          NavigationDestination(
            icon: Icon(Icons.hub_outlined),
            selectedIcon: Icon(Icons.hub),
            label: 'Réseau',
          ),
          NavigationDestination(icon: Icon(Icons.tune), label: 'Réglages'),
        ],
      ),
    );
  }

  List<Widget> _conversations(MeshRouter r, MeshNetwork n) {
    final waiting = r.messages
        .where(
          (m) =>
              m.mine &&
              m.state != MessageState.delivered &&
              m.state != MessageState.expired,
        )
        .length;
    final contacts = r.contacts.values.toList();
    return [
      const Text(
        'Les liens restent.\nLes messages avancent.',
        style: TextStyle(
          fontSize: 29,
          fontWeight: FontWeight.w700,
          height: 1.2,
        ),
      ),
      const SizedBox(height: 12),
      const Text(
        'Messagerie privée, de téléphone en téléphone.',
        style: TextStyle(color: _muted, height: 1.5),
      ),
      const SizedBox(height: 24),
      _Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  n.running
                      ? Icons.bluetooth_connected
                      : Icons.bluetooth_disabled,
                  color: _mint,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    n.running
                        ? 'Réseau de proximité actif'
                        : 'Prêt, même sans Internet',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              '${n.peers.where((p) => p.bearer == Bearer.bluetooth).length} voisin(s) · $waiting en attente · ${r.relayCount} en relais',
              style: const TextStyle(color: _muted),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: n.busy
                    ? null
                    : () {
                        setState(() => _wanted = !n.running);
                        unawaited(_applyNetwork());
                      },
                icon: Icon(n.running ? Icons.pause : Icons.bluetooth_searching),
                label: Text(
                  n.busy
                      ? 'Connexion…'
                      : n.running
                      ? 'Mettre le réseau en pause'
                      : 'Démarrer le réseau',
                ),
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'Gardez l’application ouverte pour échanger. La file chiffrée reste sur ce téléphone entre les rencontres.',
              style: TextStyle(fontSize: 12, color: _muted, height: 1.5),
            ),
          ],
        ),
      ),
      const SizedBox(height: 24),
      const Text(
        'Conversations',
        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 12),
      if (contacts.isEmpty)
        const _Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.person_add_alt_1, color: _mint, size: 30),
              SizedBox(height: 12),
              Text(
                'Votre premier lien commence ici.',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              SizedBox(height: 8),
              Text(
                'Échangez vos cartes QR en personne. Vous pourrez ensuite écrire, même si votre contact est absent.',
                style: TextStyle(color: _muted, height: 1.5),
              ),
            ],
          ),
        ),
      for (final c in contacts)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _Panel(
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(
                backgroundColor: const Color(0xff254137),
                child: Icon(
                  c.blocked ? Icons.block : Icons.person_outline,
                  color: _mint,
                ),
              ),
              title: Text(
                c.name.isEmpty ? c.id.substring(0, 8) : c.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                _lastMessage(r, c),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => MeshConversation(
                    router: r,
                    contact: c,
                    files: _files,
                    live: _live,
                  ),
                ),
              ),
            ),
          ),
        ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          FilledButton.icon(
            onPressed: () => _import(scan: true),
            icon: const Icon(Icons.qr_code_scanner),
            label: const Text('Scanner un contact'),
          ),
          TextButton(onPressed: _import, child: const Text('Coller un code')),
        ],
      ),
    ];
  }

  String _lastMessage(MeshRouter r, Contact c) {
    if (c.blocked) return 'Contact bloqué';
    final files =
        _files?.transfers.values
            .where((a) => a.contactId == c.id && a.state != FileState.removed)
            .toList()
          ?..sort((a, b) => b.created.compareTo(a.created));
    final texts = r.messages.where((m) => m.contactId == c.id).toList();
    if (files != null &&
        files.isNotEmpty &&
        (texts.isEmpty || files.first.created >= texts.last.created)) {
      return '📎 ${files.first.manifest.name} · ${attachmentStatus(files.first, _files!.connected(files.first))}';
    }
    final rows = r.messages.where((m) => m.contactId == c.id);
    return rows.isEmpty
        ? 'Contact vérifié · commencer à écrire'
        : rows.last.text;
  }

  List<Widget> _connections(MeshRouter r, MeshNetwork n) => [
    const Text(
      'Chaque rencontre compte.',
      style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700),
    ),
    const SizedBox(height: 12),
    const Text(
      'Les voisins peuvent porter les enveloppes chiffrées sans lire leur contenu. Une livraison dépend d’un chemin réel jusqu’au destinataire.',
      style: TextStyle(color: _muted, height: 1.5),
    ),
    const SizedBox(height: 22),
    _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            n.running
                ? (n.scanning
                      ? 'Recherche de voisins…'
                      : 'À l’écoute des prochains voisins')
                : 'Bluetooth en pause',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 10),
          if (n.peers.where((p) => p.bearer == Bearer.bluetooth).isEmpty)
            const Text(
              'Aucun voisin connecté pour le moment.',
              style: TextStyle(color: _muted),
            ),
          for (final p in n.peers.where((p) => p.bearer == Bearer.bluetooth))
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.bluetooth_connected, color: _mint),
              title: Text(p.label),
              subtitle: Text(p.id.substring(0, 16)),
            ),
          TextButton(
            onPressed: () => _run(n.settings),
            child: const Text('Réglages Bluetooth de l’application'),
          ),
        ],
      ),
    ),
    const SizedBox(height: 20),
    const Text(
      'Passerelle LoRa',
      style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
    ),
    const SizedBox(height: 10),
    _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.cell_tower, color: _mint, size: 30),
          const SizedBox(height: 12),
          Text(
            n.radioStatus,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 12),
          const Text(
            'Un boîtier Meshtastic Bluetooth est nécessaire de chaque côté de la liaison LoRa. Configurez d’abord la région et le même canal sur les boîtiers avec l’application Meshtastic, puis fermez-la pour libérer la connexion.',
            style: TextStyle(color: _muted, height: 1.5),
          ),
          const SizedBox(height: 12),
          const Text(
            'MQTT et uplink/downlink doivent être désactivés. Les réglages des autres relais ne peuvent pas être garantis. Texte court uniquement ; extension à valider sur votre matériel.',
            style: TextStyle(color: _muted, height: 1.5),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<int>(
            initialValue: _channel,
            decoration: const InputDecoration(
              labelText: 'Index du canal Meshtastic',
            ),
            items: List.generate(
              8,
              (i) => DropdownMenuItem(value: i, child: Text('Canal $i')),
            ),
            onChanged: n.radioBusy
                ? null
                : (v) => setState(() => _channel = v ?? 0),
          ),
          const SizedBox(height: 12),
          if (!n.running)
            const Text(
              'Démarrez le réseau depuis Messages pour rechercher les boîtiers.',
            ),
          if (n.running && n.radios.isEmpty)
            const Text(
              'Aucun boîtier détecté. Vérifiez qu’il annonce son service Bluetooth.',
            ),
          for (final radio in n.radios.values)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.router_outlined),
              title: Text(radio.name),
              subtitle: Text('${radio.rssi} dBm'),
              trailing: IconButton(
                tooltip: 'Connecter ce boîtier',
                onPressed: n.radioBusy
                    ? null
                    : () =>
                          _run(() => n.connectRadio(radio, channel: _channel)),
                icon: const Icon(Icons.link),
              ),
            ),
          if (n.radioBusy) const LinearProgressIndicator(),
          if (n.peers.any((p) => p.bearer == Bearer.lora))
            TextButton(
              onPressed: () => _run(n.disconnectRadio),
              child: const Text('Déconnecter le boîtier'),
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Autoriser les envois LoRa'),
            subtitle: const Text(
              '160 octets par message. Jusqu’à 3 tentatives espacées ; réception finale confirmée séparément.',
            ),
            value: r.loraEnabled,
            onChanged: (v) => _run(() => r.configure(lora: v)),
          ),
        ],
      ),
    ),
  ];

  List<Widget> _settings(MeshRouter r) => [
    if (_fileError != null)
      Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Text(_fileError!, style: const TextStyle(color: Colors.orange)),
      ),
    const Text(
      'Votre identité. Vos choix.',
      style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700),
    ),
    const SizedBox(height: 20),
    _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.person_outline, color: _mint),
            title: Text(r.identity.contact.name),
            subtitle: const Text('Nom affiché sur votre carte publique'),
            trailing: const Icon(Icons.edit_outlined),
            onTap: () async {
              final name = await _input(
                context,
                'Votre nom',
                '64 octets maximum',
                initial: r.identity.contact.name,
              );
              if (name != null) await _run(() => r.configure(name: name));
            },
          ),
          SelectableText(
            r.identity.contact.fingerprint,
            style: const TextStyle(fontFamily: 'monospace', color: _muted),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => showContactCard(context, r.identity.contact),
            icon: const Icon(Icons.qr_code),
            label: const Text('Afficher ma carte'),
          ),
        ],
      ),
    ),
    const SizedBox(height: 16),
    _Panel(
      child: Column(
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: r.relayEnabled,
            onChanged: (v) => _run(() => r.configure(relay: v)),
            title: const Text('Aider en devenant relais'),
            subtitle: Text(
              'Conserver et transmettre les enveloppes d’autres personnes. ${r.relayCount} en attente. Utilise batterie et stockage. Désactiver efface ces copies locales.',
            ),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<int>(
            initialValue: r.lifetimeHours,
            decoration: const InputDecoration(
              labelText: 'Expiration des nouveaux messages',
            ),
            items: const [
              DropdownMenuItem(value: 1, child: Text('1 heure')),
              DropdownMenuItem(value: 24, child: Text('24 heures')),
              DropdownMenuItem(value: 168, child: Text('7 jours')),
            ],
            onChanged: (v) => _run(() => r.configure(hours: v)),
          ),
        ],
      ),
    ),
    const SizedBox(height: 16),
    _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Coffre local chiffré',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 10),
          Text(
            '${r.messages.length} / 1 000 messages · ${r.bundles.length} / 128 enveloppes',
          ),
          const SizedBox(height: 10),
          const Text(
            'Les clés sont liées à ce téléphone. Désinstaller l’application ou perdre l’appareil peut rendre l’historique irrécupérable. Pas de sauvegarde cloud ni de récupération par serveur.',
            style: TextStyle(color: _muted, height: 1.5),
          ),
          TextButton(
            onPressed: () async {
              final accepted = await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Text('Effacer les messages terminés ?'),
                  content: const Text(
                    'Les messages reçus, livrés ou expirés seront retirés. Leurs reçus encore en attente seront aussi effacés : un expéditeur pourrait alors rester sans confirmation. Vos messages sortants en attente seront conservés.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Annuler'),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Effacer'),
                    ),
                  ],
                ),
              );
              if (accepted == true) await _run(r.clearHistory);
            },
            child: const Text('Nettoyer l’historique des textes'),
          ),
        ],
      ),
    ),
    const SizedBox(height: 16),
    const Text(
      'NexoBluth 2.2 · version de développement\nChiffrement de bout en bout AES-256-GCM, identité vérifiée par QR. Protocole non audité. Les identifiants et horaires de circulation restent visibles aux relais. Aucun réseau mondial n’est garanti. Sur iOS et Android, le relais est prévu application ouverte.\n\nFichiers : Bluetooth direct, 25 Mo maximum par fichier, 32 fichiers et 200 Mo de copies réservées. Supprimez les copies depuis les conversations pour libérer de la place. Les pièces jointes ne passent pas par LoRa ni par les relais.',
      style: TextStyle(fontSize: 12, color: _muted, height: 1.6),
    ),
  ];
}

class MeshConversation extends StatefulWidget {
  const MeshConversation({
    super.key,
    required this.router,
    required this.contact,
    this.files,
    this.live,
  });
  final MeshRouter router;
  final Contact contact;
  final AttachmentManager? files;
  final LiveController? live;
  @override
  State<MeshConversation> createState() => _MeshConversationState();
}

class _MeshConversationState extends State<MeshConversation> {
  final _draft = TextEditingController();
  bool _sending = false;
  bool _picking = false;
  Future<void> _recordVoice() async {
    if (widget.files == null || widget.live?.busy == true) return;
    await AudioPlayback.instance.stop();
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) =>
          VoiceNoteSheet(files: widget.files!, contactId: widget.contact.id),
    );
  }

  Future<void> _talkie() async {
    final live = widget.live;
    if (live == null) return;
    try {
      if (!live.busy) await live.call(widget.contact.id);
      if (mounted) await showLiveVoice(context, live);
    } catch (e) {
      if (mounted) _notice(context, e);
    }
  }

  Future<void> _attach() async {
    if (_picking || widget.files == null) return;
    setState(() => _picking = true);
    try {
      final picked = await FilePicker.pickFile(
        dialogTitle: 'Photo, document ou vidéo · 25 Mo maximum',
        type: FileType.custom,
        allowedExtensions: attachmentTypes.keys.toList(),
      );
      if (picked == null || !mounted) return;
      final size = await picked.length();
      if (size == null || size < 1 || size > maxAttachmentBytes) {
        throw StateError('Choisissez un fichier local de 1 octet à 25 Mo.');
      }
      final name = safeAttachmentName(picked.name);
      if (!mounted) return;
      final send = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Envoyer ce fichier ?'),
          content: Text(
            '$name\n${fileSizeLabel(size)}\n\nLes deux téléphones doivent rester à proximité, NexoBluth ouvert. Les vidéos peuvent prendre plusieurs minutes. Le destinataire devra accepter le transfert.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Chiffrer et envoyer'),
            ),
          ],
        ),
      );
      if (send != true) return;
      await widget.files!.sendFile(
        widget.contact.id,
        name,
        size,
        picked.readAsByteStream(),
      );
    } catch (e) {
      if (mounted) _notice(context, e);
    } finally {
      try {
        await FilePicker.clearTemporaryFiles();
      } catch (_) {
        /* OS cache cleanup may be unavailable. */
      }
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _send() async {
    if (_sending || _draft.text.trim().isEmpty) return;
    setState(() => _sending = true);
    try {
      await widget.router.sendText(widget.contact.id, _draft.text);
      _draft.clear();
    } catch (e) {
      if (mounted) _notice(context, e);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  void dispose() {
    _draft.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.router, widget.files, widget.live]),
    builder: (context, _) {
      final r = widget.router,
          c = r.contacts[widget.contact.id] ?? widget.contact;
      final rows = <({int created, MailMessage? message, Attachment? file})>[
        ...r.messages
            .where((m) => m.contactId == c.id)
            .map((m) => (created: m.created, message: m, file: null)),
        ...?widget.files?.transfers.values
            .where((a) => a.contactId == c.id && a.state != FileState.removed)
            .map((a) => (created: a.created, message: null, file: a)),
      ]..sort((a, b) => b.created.compareTo(a.created));
      return Scaffold(
        appBar: AppBar(
          title: Text(c.name.isEmpty ? 'Conversation' : c.name),
          actions: [
            if (widget.live != null)
              IconButton(
                tooltip: 'Talkie-walkie en direct',
                onPressed: c.blocked ? null : _talkie,
                icon: Icon(
                  Icons.settings_voice,
                  color: widget.live!.busy ? _mint : null,
                ),
              ),
            PopupMenuButton<String>(
              onSelected: (value) async {
                if (value == 'card') {
                  await showContactCard(context, c);
                  return;
                }
                try {
                  await r.block(c.id, !c.blocked);
                } catch (e) {
                  if (context.mounted) _notice(context, e);
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'card',
                  child: Text('Vérifier l’empreinte'),
                ),
                PopupMenuItem(
                  value: 'block',
                  child: Text(c.blocked ? 'Débloquer' : 'Bloquer'),
                ),
              ],
            ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: Text(
                  c.blocked
                      ? 'Contact bloqué. Les copies déjà parties ne peuvent pas être rappelées.'
                      : 'Chiffré de bout en bout · le reçu confirme la réception, pas la lecture.',
                  style: const TextStyle(color: _muted, fontSize: 12),
                  textAlign: TextAlign.center,
                ),
              ),
              if (widget.live?.busy == true)
                TextButton.icon(
                  onPressed: _talkie,
                  icon: const Icon(Icons.settings_voice),
                  label: Text(
                    widget.live!.session!.state == LiveState.incoming
                        ? 'Invitation au direct · accepter ou refuser'
                        : 'Direct en cours · ouvrir les commandes',
                  ),
                ),
              Expanded(
                child: rows.isEmpty
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(32),
                          child: Text(
                            'Écrivez maintenant. Le message attendra une rencontre ou un chemin de relais.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: _muted),
                          ),
                        ),
                      )
                    : ListView.builder(
                        reverse: true,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        itemCount: rows.length,
                        itemBuilder: (context, index) {
                          final row = rows[index];
                          if (row.file != null) {
                            return AttachmentCard(
                              key: ValueKey(row.file!.id),
                              attachment: row.file!,
                              manager: widget.files!,
                            );
                          }
                          final m = row.message!;
                          final time = DateTime.fromMillisecondsSinceEpoch(
                            m.created * 1000,
                          ).toLocal();
                          return Align(
                            alignment: m.mine
                                ? Alignment.centerRight
                                : Alignment.centerLeft,
                            child: Container(
                              constraints: BoxConstraints(
                                maxWidth:
                                    MediaQuery.sizeOf(context).width
                                        .clamp(280, 700) *
                                    .84,
                              ),
                              margin: const EdgeInsets.only(bottom: 12),
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: m.mine
                                    ? const Color(0xff20463e)
                                    : const Color(0xff142331),
                                borderRadius: BorderRadius.circular(18),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SelectableText(
                                    m.text,
                                    style: const TextStyle(
                                      fontSize: 16,
                                      height: 1.4,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')} · ${m.mine ? messageStatus(m.state) : 'Reçu'}',
                                    style: const TextStyle(
                                      color: _muted,
                                      fontSize: 11,
                                    ),
                                  ),
                                  if (m.mine &&
                                      m.state != MessageState.delivered &&
                                      m.state != MessageState.expired)
                                    TextButton(
                                      onPressed: () async {
                                        try {
                                          await r.cancel(m.id);
                                        } catch (e) {
                                          if (context.mounted) {
                                            _notice(context, e);
                                          }
                                        }
                                      },
                                      child: const Text(
                                        'Arrêter mes tentatives',
                                        style: TextStyle(fontSize: 11),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
              if (_picking)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 20),
                  child: Column(
                    children: [
                      LinearProgressIndicator(),
                      SizedBox(height: 4),
                      Text(
                        'Préparation de la pièce jointe…',
                        style: TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                ),
              if (widget.files?.error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Text(
                    widget.files!.error!,
                    style: const TextStyle(fontSize: 12, color: Colors.orange),
                  ),
                ),
              if (widget.files?.suspended == true)
                const Text(
                  'Fichiers en pause pendant le talkie-walkie.',
                  style: TextStyle(fontSize: 11),
                ),
              if (widget.files != null)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 20),
                  child: Text(
                    'Pièces jointes : 25 Mo max. · Bluetooth direct · application ouverte',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: _muted, fontSize: 11),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (widget.files != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 22),
                        child: IconButton(
                          tooltip:
                              'Joindre une photo, un document ou une vidéo',
                          onPressed:
                              c.blocked || _picking || !widget.files!.available
                              ? null
                              : _attach,
                          icon: const Icon(Icons.attach_file),
                        ),
                      ),
                    Expanded(
                      child: TextField(
                        controller: _draft,
                        enabled: !c.blocked && !_sending,
                        minLines: 1,
                        maxLines: 5,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          hintText: 'Votre message…',
                          counterText:
                              '${utf8.encode(_draft.text.trim()).length} / ${r.loraEnabled ? 160 : 1024} octets',
                        ),
                        textCapitalization: TextCapitalization.sentences,
                      ),
                    ),
                    const SizedBox(width: 4),
                    if (widget.files != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 22),
                        child: IconButton(
                          tooltip: 'Enregistrer un message vocal',
                          onPressed:
                              c.blocked || _picking || widget.live?.busy == true
                              ? null
                              : _recordVoice,
                          icon: const Icon(Icons.mic_none),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 22),
                      child: IconButton.filled(
                        tooltip: 'Envoyer',
                        onPressed:
                            c.blocked || _sending || _draft.text.trim().isEmpty
                            ? null
                            : _send,
                        icon: const Icon(Icons.arrow_upward),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Material(
    color: const Color(0xff142331),
    shape: RoundedRectangleBorder(
      side: const BorderSide(color: Color(0xff223846)),
      borderRadius: BorderRadius.circular(22),
    ),
    clipBehavior: Clip.antiAlias,
    child: Padding(padding: const EdgeInsets.all(18), child: child),
  );
}

Future<String?> _input(
  BuildContext context,
  String title,
  String hint, {
  String initial = '',
}) async {
  final controller = TextEditingController(text: initial);
  final result = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        maxLength: 200,
        decoration: InputDecoration(hintText: hint),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, controller.text),
          child: const Text('Continuer'),
        ),
      ],
    ),
  );
  // The route can still animate out using its TextField.
  await Future<void>.delayed(const Duration(milliseconds: 300));
  controller.dispose();
  return result;
}

Future<void> showContactCard(BuildContext context, Contact contact) =>
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(contact.name.isEmpty ? 'Carte de contact' : contact.name),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                color: Colors.white,
                padding: const EdgeInsets.all(12),
                child: SizedBox(
                  width: 220,
                  height: 220,
                  child: QrImageView(
                    data: contact.code,
                    padding: EdgeInsets.zero,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              SelectableText(
                contact.fingerprint,
                textAlign: TextAlign.center,
                style: const TextStyle(fontFamily: 'monospace', color: _mint),
              ),
              const SizedBox(height: 12),
              const Text(
                'Carte publique : elle ne contient aucune clé privée. Échangez et vérifiez vos cartes dans les deux sens.',
                style: TextStyle(color: _muted, fontSize: 12),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: contact.code));
              if (context.mounted) _notice(context, 'Code public copié.');
            },
            child: const Text('Copier le code'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Fermer'),
          ),
        ],
      ),
    );
