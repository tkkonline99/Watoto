import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../offline/offline_providers.dart';

/// Child-specific sensory and learning comfort preferences, persisted in
/// [OfflineStore] when available.
class AccessibilitySettings {
  const AccessibilitySettings({
    this.calmMode = false,
    this.dyslexiaFont = false,
    this.slowNarration = false,
  });

  final bool calmMode;
  final bool dyslexiaFont;
  final bool slowNarration;

  AccessibilitySettings copyWith({
    bool? calmMode,
    bool? dyslexiaFont,
    bool? slowNarration,
  }) =>
      AccessibilitySettings(
        calmMode: calmMode ?? this.calmMode,
        dyslexiaFont: dyslexiaFont ?? this.dyslexiaFont,
        slowNarration: slowNarration ?? this.slowNarration,
      );

  Map<String, dynamic> toJson() => {
        'calmMode': calmMode,
        'dyslexiaFont': dyslexiaFont,
        'slowNarration': slowNarration,
      };

  static AccessibilitySettings fromJson(Map<String, dynamic> json) =>
      AccessibilitySettings(
        calmMode: json['calmMode'] == true,
        dyslexiaFont: json['dyslexiaFont'] == true,
        slowNarration: json['slowNarration'] == true,
      );
}

class AccessibilitySettingsNotifier extends Notifier<AccessibilitySettings> {
  static const _storageKey = 'a11y_comfort_v1';

  @override
  AccessibilitySettings build() {
    try {
      final raw = ref.read(offlineStoreProvider).getCustomSetting(_storageKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          return AccessibilitySettings.fromJson(
            decoded.cast<String, dynamic>(),
          );
        }
      }
    } catch (_) {
      // Bare unit tests may not mount offlineStoreProvider.
    }
    return const AccessibilitySettings();
  }

  void _save(AccessibilitySettings next) {
    state = next;
    try {
      ref
          .read(offlineStoreProvider)
          .setCustomSetting(_storageKey, jsonEncode(next.toJson()));
    } catch (_) {}
  }

  void toggleCalmMode(bool value) => _save(state.copyWith(calmMode: value));
  void toggleDyslexiaFont(bool value) =>
      _save(state.copyWith(dyslexiaFont: value));
  void toggleSlowNarration(bool value) =>
      _save(state.copyWith(slowNarration: value));
}

final accessibilitySettingsProvider =
    NotifierProvider<AccessibilitySettingsNotifier, AccessibilitySettings>(
  AccessibilitySettingsNotifier.new,
);
