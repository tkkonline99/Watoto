import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/offline/hive_key_manager.dart';
import '../../core/offline/offline_providers.dart';
import '../../core/theme/watoto_theme.dart';
import '../../l10n/gen/app_localizations.dart';
import '../../router/return_to.dart';

/// The grown-up gate in front of the Parent Zone, the paywall and the account
/// screen (route `/parent/unlock`, docs/16 §16.1).
class ParentZoneGateScreen extends ConsumerStatefulWidget {
  const ParentZoneGateScreen({super.key});

  @override
  ConsumerState<ParentZoneGateScreen> createState() =>
      _ParentZoneGateScreenState();
}

class _ParentZoneGateScreenState extends ConsumerState<ParentZoneGateScreen> {
  final _secret = TextEditingController();
  bool _error = false;
  Timer? _lockTicker;

  bool get _usePin => ref.read(offlineStoreProvider).hasPin;

  bool _isLocked(OfflineStore store) =>
      _usePin ? store.isPinLocked : store.isPasswordLocked;

  @override
  void initState() {
    super.initState();
    unawaited(HiveKeyManager.setSecureScreen(true));
    _watchLockout();
  }

  @override
  void dispose() {
    unawaited(HiveKeyManager.setSecureScreen(false));
    _lockTicker?.cancel();
    _secret.dispose();
    super.dispose();
  }

  void _watchLockout() {
    final store = ref.read(offlineStoreProvider);
    if (_lockTicker != null || !_isLocked(store)) return;
    _lockTicker = Timer.periodic(const Duration(seconds: 1), (ticker) {
      if (!mounted) return ticker.cancel();
      if (!_isLocked(ref.read(offlineStoreProvider))) {
        ticker.cancel();
        _lockTicker = null;
      }
      setState(() {});
    });
  }

  void _passed() {
    ref.read(sessionProvider.notifier).unlockParent();
    context.go(returnTo(context) ?? '/parent');
  }

  Future<void> _submit() async {
    final store = ref.read(offlineStoreProvider);
    final result = _usePin
        ? await store.tryPin(_secret.text)
        : await store.tryAccountPassword(_secret.text);
    if (!mounted) return;
    if (result == 'ok') return _passed();
    _secret.clear();
    setState(() => _error = result != 'locked');
    _watchLockout();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final store = ref.watch(offlineStoreProvider);
    final usePin = store.hasPin;
    final locked = usePin ? store.isPinLocked : store.isPasswordLocked;
    final lockLeft = usePin ? store.pinLockRemaining : store.passwordLockRemaining;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        leading: IconButton(
          icon: const Icon(Icons.close, color: WatotoColors.deep),
          onPressed: () => context.go('/'),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('🔐', style: TextStyle(fontSize: 56)),
                const SizedBox(height: 12),
                Text(
                  l10n.enterPinTitle,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  usePin ? l10n.enterPinSubtitle : l10n.enterPasswordSubtitle,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                if (locked && lockLeft != null) ...[
                  Text(
                    l10n.pinLockedFor((lockLeft.inMilliseconds / 1000).ceil()),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: WatotoColors.berry,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                TextField(
                  controller: _secret,
                  keyboardType: usePin ? TextInputType.number : null,
                  obscureText: true,
                  enabled: !locked,
                  enableSuggestions: false,
                  autocorrect: false,
                  inputFormatters:
                      usePin ? [FilteringTextInputFormatter.digitsOnly] : null,
                  maxLength: usePin ? 4 : null,
                  textAlign: usePin ? TextAlign.center : TextAlign.start,
                  autofocus: true,
                  onSubmitted: (_) => _submit(),
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    errorText: _error && !locked
                        ? (usePin ? l10n.wrongPin : l10n.wrongPassword)
                        : null,
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: locked ? null : _submit,
                  child: Text(l10n.unlock),
                ),
                const SizedBox(height: 4),
                TextButton(
                  onPressed: () =>
                      context.push(usePin ? '/pin-reset' : '/password-reset'),
                  child: Text(
                    usePin ? l10n.forgotPinTitle : l10n.forgotPasswordTitle,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
