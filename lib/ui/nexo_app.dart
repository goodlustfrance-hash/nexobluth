import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../chat/chat_controller.dart';
import '../chat/chat_session.dart';
import 'invitation_scanner.dart';

const _ink = Color(0xff0c1520);
const _panel = Color(0xff142331);
const _mint = Color(0xff8aefcf);
const _muted = Color(0xffa6b8c5);

class NexoApp extends StatelessWidget {
  const NexoApp({super.key, this.controller, this.home});
  final ChatController? controller;
  final Widget? home;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'NexoBluth',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: _ink,
      colorScheme: ColorScheme.fromSeed(
        seedColor: _mint,
        brightness: Brightness.dark,
        primary: _mint,
        surface: _panel,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: _panel,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: BorderSide.none,
        ),
        contentPadding: const EdgeInsets.all(18),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 56),
          foregroundColor: _ink,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 56),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
        ),
      ),
    ),
    home: home ?? NexoHome(controller: controller),
  );
}

class NexoHome extends StatefulWidget {
  const NexoHome({super.key, this.controller});
  final ChatController? controller;
  @override
  State<NexoHome> createState() => _NexoHomeState();
}

class _NexoHomeState extends State<NexoHome> with WidgetsBindingObserver {
  late final ChatController c = widget.controller ?? ChatController();
  final _draft = TextEditingController();
  final _scroll = ScrollController();
  bool _showInvitation = false;
  int _count = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    c.addListener(_changed);
  }

  void _changed() {
    if (!mounted) return;
    final count = c.session?.messages.length ?? 0;
    if (count != _count) {
      _count = count;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          unawaited(
            _scroll.animateTo(
              _scroll.position.maxScrollExtent,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOut,
            ),
          );
        }
      });
    }
    setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Don't end a session for a temporary permission dialog (inactive).
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      c.suspend();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    c.removeListener(_changed);
    if (widget.controller == null) c.dispose();
    _draft.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _join() async {
    final input = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rejoindre une conversation'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Saisissez l’invitation affichée sur l’autre téléphone.',
              ),
              const SizedBox(height: 20),
              OutlinedButton.icon(
                onPressed: () => Navigator.pop(context, '@scan'),
                icon: const Icon(Icons.qr_code_scanner_rounded),
                label: const Text('Scanner le QR'),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: input,
                maxLines: 3,
                maxLength: 100,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(
                  hintText: 'NXB1-…',
                  labelText: 'Invitation secrète',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, input.text),
            child: const Text('Rechercher'),
          ),
        ],
      ),
    );
    // The dialog's TextField is disposed after its reverse transition.
    Future<void>.delayed(const Duration(seconds: 1), input.dispose);
    if (!mounted || code == null) return;
    if (code == '@scan') {
      final scanned = await Navigator.of(context).push<String>(
        MaterialPageRoute(builder: (_) => const InvitationScanner()),
      );
      if (mounted && scanned != null) await c.join(scanned);
    } else {
      await c.join(code);
    }
  }

  Future<void> _leave() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Quitter la conversation ?'),
        content: const Text(
          'Les messages et l’invitation seront effacés de cette session.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Rester'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Quitter'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      _draft.clear();
      _showInvitation = false;
      await c.leave();
    }
  }

  Future<void> _send() async {
    final text = _draft.text.trim();
    if (text.isEmpty || c.session?.ready != true || c.session!.sending) return;
    if (utf8.encode(text).length > 2048) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Message trop long : 2 048 octets maximum, soit environ 500 à 2 000 caractères.',
          ),
        ),
      );
      return;
    }
    _draft.clear();
    await c.send(text);
  }

  @override
  Widget build(BuildContext context) {
    final home = c.stage == ChatStage.home;
    final chatting = c.session != null;
    return PopScope(
      canPop: home,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !c.busy) unawaited(_leave());
      },
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 22, 16, 16),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: _mint,
                            borderRadius: BorderRadius.circular(15),
                          ),
                          child: const Icon(
                            Icons.bluetooth_connected_rounded,
                            color: _ink,
                            size: 25,
                          ),
                        ),
                        const SizedBox(width: 12),
                        const Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(text: 'Nexo'),
                              TextSpan(
                                text: 'Bluth',
                                style: TextStyle(color: _mint),
                              ),
                            ],
                          ),
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.8,
                          ),
                        ),
                        const Spacer(),
                        if (!home)
                          IconButton(
                            tooltip: 'Quitter',
                            onPressed: c.busy ? null : _leave,
                            icon: const Icon(Icons.close_rounded),
                          ),
                      ],
                    ),
                  ),
                  if (c.busy) const LinearProgressIndicator(minHeight: 2),
                  if (c.error != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 8,
                      ),
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: const Color(0xff423023),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(
                                  Icons.info_outline,
                                  size: 20,
                                  color: Color(0xffffcb96),
                                ),
                                const SizedBox(width: 10),
                                Expanded(child: Text(c.error!)),
                              ],
                            ),
                            if (c.stage == ChatStage.ended)
                              Wrap(
                                spacing: 12,
                                children: [
                                  TextButton(
                                    onPressed: c.busy ? null : c.restart,
                                    child: const Text('Reconnecter'),
                                  ),
                                  TextButton(
                                    onPressed: c.openSettings,
                                    child: const Text('Réglages Bluetooth'),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ),
                    ),
                  Expanded(
                    child: home
                        ? _welcome()
                        : chatting
                        ? _chat()
                        : _lobby(),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _welcome() => ListView(
    padding: const EdgeInsets.fromLTRB(28, 22, 28, 28),
    children: [
      const Align(
        alignment: Alignment.centerLeft,
        child: _Pill(
          icon: Icons.wifi_off_rounded,
          text: 'SANS INTERNET · SANS COMPTE',
        ),
      ),
      const SizedBox(height: 32),
      const Text(
        'Tout près.\nEn toute confiance.',
        style: TextStyle(
          fontSize: 42,
          height: 1.08,
          fontWeight: FontWeight.w800,
          letterSpacing: -1.8,
        ),
      ),
      const SizedBox(height: 18),
      const Text(
        'Vos mots passent d’un téléphone à l’autre, directement par Bluetooth.',
        style: TextStyle(fontSize: 17, height: 1.5, color: _muted),
      ),
      const SizedBox(height: 28),
      Container(
        height: 158,
        decoration: BoxDecoration(
          color: _panel,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: const Color(0xff283c49)),
        ),
        child: const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Expanded(child: _Phone(label: 'Vous')),
            Expanded(
              flex: 2,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.lock_outline_rounded, color: _mint, size: 28),
                  SizedBox(height: 8),
                  FittedBox(
                    child: Text(
                      '······ BLE ······',
                      style: TextStyle(color: _mint, letterSpacing: 2),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(child: _Phone(label: 'Votre proche')),
          ],
        ),
      ),
      const SizedBox(height: 28),
      FilledButton.icon(
        onPressed: c.busy ? null : c.create,
        icon: const Icon(Icons.add_rounded),
        label: const Text(
          'Créer une conversation',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
        ),
      ),
      const SizedBox(height: 12),
      OutlinedButton.icon(
        onPressed: c.busy ? null : _join,
        icon: const Icon(Icons.link_rounded),
        label: const Text('J’ai une invitation'),
      ),
      const SizedBox(height: 28),
      const _Fact(
        icon: Icons.enhanced_encryption_outlined,
        title: 'Privé, de bout en bout',
        detail: 'Seuls les deux téléphones possédant l’invitation peuvent lire les messages.',
      ),
      const SizedBox(height: 18),
      const _Fact(
        icon: Icons.memory_rounded,
        title: 'Une conversation éphémère',
        detail: 'Aucun historique enregistré. Gardez l’application ouverte sur les deux téléphones.',
      ),
      const SizedBox(height: 26),
      const Text(
        'MODE PROXIMITÉ  /  2 TÉLÉPHONES',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 11, letterSpacing: 2, color: _muted),
      ),
    ],
  );

  Widget _lobby() => ListView(
    padding: const EdgeInsets.all(28),
    children: [
      _Pill(
        icon: c.host ? Icons.cell_tower_rounded : Icons.radar_rounded,
        text: c.host ? 'CONVERSATION OUVERTE' : 'RECHERCHE À PROXIMITÉ',
      ),
      const SizedBox(height: 28),
      Text(
        c.host ? 'Invitez votre proche.' : 'Retrouvez votre proche.',
        style: const TextStyle(
          fontSize: 32,
          fontWeight: FontWeight.w800,
          letterSpacing: -1,
        ),
      ),
      const SizedBox(height: 16),
      Text(
        c.host
            ? 'Sur l’autre téléphone, ouvrez NexoBluth puis « J’ai une invitation ».'
            : 'Le téléphone qui a créé la conversation doit garder NexoBluth ouvert.',
        style: const TextStyle(color: _muted, fontSize: 16, height: 1.5),
      ),
      const SizedBox(height: 24),
      if (c.host) ...[
        Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: _panel,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'SALON ${c.invitation!.shortId}',
                style: const TextStyle(color: _mint, letterSpacing: 2),
              ),
              const SizedBox(height: 14),
              if (_showInvitation) ...[
                Center(
                  child: QrImageView(
                    data: c.invitation!.code,
                    size: 210,
                    backgroundColor: Colors.white,
                    padding: const EdgeInsets.all(12),
                    semanticsLabel: 'Invitation secrète à scanner',
                  ),
                ),
                const SizedBox(height: 16),
              ],
              if (_showInvitation)
                SelectableText(
                  c.invitation!.code,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 17,
                    height: 1.5,
                  ),
                )
              else
                const Text(
                  'Votre invitation est secrète.',
                  style: TextStyle(fontSize: 18),
                ),
              const SizedBox(height: 12),
              TextButton.icon(
                onPressed: () =>
                    setState(() => _showInvitation = !_showInvitation),
                icon: Icon(
                  _showInvitation
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                ),
                label: Text(
                  _showInvitation
                      ? 'Masquer l’invitation'
                      : 'Afficher l’invitation',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        const Text(
          'Montrez ce code uniquement à votre interlocuteur. Une nouvelle conversation génère un nouveau secret.',
          style: TextStyle(color: _muted, height: 1.5),
        ),
      ] else ...[
        if (c.nearby.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Column(
              children: [
                Icon(Icons.radar_rounded, size: 64, color: _mint),
                SizedBox(height: 16),
                Text('Aucun téléphone trouvé pour le moment.'),
                SizedBox(height: 8),
                Text(
                  'La recherche dure 25 secondes.',
                  style: TextStyle(color: _muted),
                ),
              ],
            ),
          ),
        for (final peer in c.nearby.values)
          Card(
            child: ListTile(
              leading: const Icon(Icons.phone_iphone_rounded, color: _mint),
              title: const Text('Conversation NexoBluth'),
              subtitle: Text('Signal : ${peer.rssi} dBm'),
              trailing: const Icon(Icons.arrow_forward_rounded),
              onTap: c.busy ? null : () => c.connect(peer),
            ),
          ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: c.busy ? null : c.restart,
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('Relancer la recherche'),
        ),
      ],
      const SizedBox(height: 32),
      const _Fact(
        icon: Icons.near_me_outlined,
        title: 'Restez à proximité',
        detail: 'La portée dépend des téléphones et des obstacles. Aucun relais longue distance n’est actif dans cette version.',
      ),
    ],
  );

  Widget _chat() {
    final session = c.session!;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
          child: Row(
            children: [
              Icon(
                session.ready
                    ? Icons.verified_user_outlined
                    : Icons.lock_clock_outlined,
                color: _mint,
                size: 21,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  session.ready
                      ? 'Conversation chiffrée · Bluetooth'
                      : c.stage == ChatStage.ended
                      ? 'Conversation déconnectée'
                      : 'Vérification de l’invitation…',
                  style: const TextStyle(color: _mint),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: session.messages.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.chat_bubble_outline_rounded,
                          size: 52,
                          color: _muted,
                        ),
                        SizedBox(height: 18),
                        Text(
                          'Un petit bonjour ?',
                          style: TextStyle(
                            fontSize: 25,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        SizedBox(height: 10),
                        Text(
                          'Vos messages restent entre vous.',
                          style: TextStyle(color: _muted),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.all(24),
                  itemCount: session.messages.length,
                  itemBuilder: (context, index) =>
                      _Bubble(message: session.messages[index]),
                ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  controller: _draft,
                  enabled: session.ready,
                  minLines: 1,
                  maxLines: 4,
                  maxLength: 2048,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: const InputDecoration(
                    hintText: 'Votre message…',
                    counterText: '',
                  ),
                  textInputAction: TextInputAction.newline,
                ),
              ),
              const SizedBox(width: 10),
              IconButton.filled(
                tooltip: 'Envoyer',
                onPressed: session.ready && !session.sending ? _send : null,
                style: IconButton.styleFrom(minimumSize: const Size(56, 56)),
                icon: Icon(
                  session.sending
                      ? Icons.hourglass_top_rounded
                      : Icons.arrow_upward_rounded,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message});
  final ChatMessage message;
  @override
  Widget build(BuildContext context) {
    final m = message;
    final time =
        '${m.time.hour.toString().padLeft(2, '0')}:${m.time.minute.toString().padLeft(2, '0')}';
    final status = switch (m.delivery) {
      Delivery.sending => 'Envoi…',
      Delivery.delivered => 'Reçu',
      Delivery.unconfirmed => 'Réception non confirmée',
    };
    return Align(
      alignment: m.mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 480),
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: m.mine ? const Color(0xff25483f) : _panel,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            SelectableText(
              m.text,
              style: const TextStyle(fontSize: 16, height: 1.45),
            ),
            const SizedBox(height: 7),
            Text(
              m.mine ? '$time · $status' : time,
              style: const TextStyle(fontSize: 11, color: _muted),
            ),
          ],
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.icon, required this.text});
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
    decoration: BoxDecoration(
      color: _panel,
      borderRadius: BorderRadius.circular(50),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: _mint),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            text,
            style: const TextStyle(
              fontSize: 10,
              letterSpacing: 1.3,
              color: _mint,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    ),
  );
}

class _Phone extends StatelessWidget {
  const _Phone({required this.label});
  final String label;
  @override
  Widget build(BuildContext context) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      const Icon(Icons.phone_iphone_rounded, size: 46, color: _muted),
      const SizedBox(height: 10),
      Text(label, style: const TextStyle(fontSize: 12, color: _muted)),
    ],
  );
}

class _Fact extends StatelessWidget {
  const _Fact({required this.icon, required this.title, required this.detail});
  final IconData icon;
  final String title;
  final String detail;
  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(icon, color: _mint, size: 22),
      const SizedBox(width: 14),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
            ),
            const SizedBox(height: 5),
            Text(
              detail,
              style: const TextStyle(color: _muted, height: 1.45, fontSize: 13),
            ),
          ],
        ),
      ),
    ],
  );
}
