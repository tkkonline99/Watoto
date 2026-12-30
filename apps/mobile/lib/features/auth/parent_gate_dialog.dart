import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/watoto_theme.dart';
import '../../l10n/gen/app_localizations.dart';
import 'auth_service.dart';
import 'parent_gate.dart';

/// Shows the FTC-style parent gate. Returns true if the adult passed.
///
/// Draws a new CSPRNG challenge each time it opens, rotates the challenge on
/// wrong guesses, and dismisses after 3 consecutive failures so it cannot be
/// brute-forced in place.
Future<bool> showParentGateDialog(BuildContext context, WidgetRef ref) async {
  ref.invalidate(parentGateChallengeProvider);
  final challenge = ref.read(parentGateChallengeProvider);
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => _ParentGateDialog(
      initialChallenge: challenge,
      nextChallenge: () {
        ref.invalidate(parentGateChallengeProvider);
        return ref.read(parentGateChallengeProvider);
      },
    ),
  );
  return result == true;
}

class _ParentGateDialog extends StatefulWidget {
  const _ParentGateDialog({
    required this.initialChallenge,
    required this.nextChallenge,
  });

  final ParentGateChallenge initialChallenge;
  final ParentGateChallenge Function() nextChallenge;

  @override
  State<_ParentGateDialog> createState() => _ParentGateDialogState();
}

class _ParentGateDialogState extends State<_ParentGateDialog> {
  static const int _maxAttempts = 3;

  final _controller = TextEditingController();
  late ParentGateChallenge _activeChallenge;
  int _failures = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _activeChallenge = widget.initialChallenge;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit(AppLocalizations l10n) {
    if (checkParentGate(_controller.text, _activeChallenge)) {
      Navigator.of(context).pop(true);
      return;
    }
    _failures += 1;
    if (_failures >= _maxAttempts) {
      Navigator.of(context).pop(false);
      return;
    }
    setState(() {
      _activeChallenge = widget.nextChallenge();
      _controller.clear();
      _error = l10n.parentGateWrong;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(
        l10n.parentGateTitle,
        style: const TextStyle(
          fontFamily: 'Baloo2',
          fontWeight: FontWeight.w800,
          color: WatotoColors.deep,
        ),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.parentGateBody(
            _activeChallenge.promptIn(l10n.localeName),
          )),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            keyboardType: TextInputType.number,
            autofocus: true,
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              errorText: _error,
            ),
            onSubmitted: (_) => _submit(l10n),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () => _submit(l10n),
          child: Text(l10n.next),
        ),
      ],
    );
  }
}
