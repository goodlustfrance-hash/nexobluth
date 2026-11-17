import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../core/invitation.dart';
import '../mesh/identity.dart';

class InvitationScanner extends StatefulWidget {
  const InvitationScanner({super.key, this.contactMode = false});
  final bool contactMode;
  @override
  State<InvitationScanner> createState() => _InvitationScannerState();
}

class _InvitationScannerState extends State<InvitationScanner> {
  bool _accepted = false;
  String _hint = 'Cadrez le QR affiché dans NexoBluth sur l’autre téléphone.';

  Future<void> _detect(BarcodeCapture capture) async {
    if (_accepted || !mounted) return;
    for (final barcode in capture.barcodes) {
      final value = barcode.rawValue;
      if (value == null) continue;
      try {
        _accepted = true;
        final code = widget.contactMode
            ? (await Contact.parse(value)).code
            : Invitation.parse(value).code;
        if (!mounted) return;
        Navigator.pop(context, code);
        return;
      } on FormatException {
        _accepted = false;
        if (!mounted) return;
        setState(
          () => _hint = 'Ce QR n’est pas une invitation NexoBluth valide.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Scanner une invitation')),
    body: Column(
      children: [
        Expanded(
          child: MobileScanner(
            onDetect: _detect,
            errorBuilder: (context, error) => const Center(
              child: Padding(
                padding: EdgeInsets.all(28),
                child: Text(
                  'Caméra indisponible. Autorisez-la dans les réglages ou revenez à la saisie du code.',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(_hint, textAlign: TextAlign.center),
          ),
        ),
      ],
    ),
  );
}
