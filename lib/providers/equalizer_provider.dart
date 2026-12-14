import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:voidmelody/logic/equalizer.dart';
import 'package:voidmelody/providers/audio_provider.dart';

/// Persisted equaliser/balance settings, mirrored onto the live player.
///
/// Every mutation updates [state] immediately (so the UI stays responsive),
/// then debounces the disk write and the libmpv `af` update so dragging a
/// slider does not hammer either one.
final equalizerProvider = NotifierProvider<EqualizerNotifier, EqualizerState>(
  EqualizerNotifier.new,
);

class EqualizerNotifier extends Notifier<EqualizerState> {
  static const String _enabledKey = 'equalizer_enabled';
  static const String _gainsKey = 'equalizer_gains';
  static const String _preampKey = 'equalizer_preamp';
  static const String _balanceKey = 'equalizer_balance';
  static const String _presetKey = 'equalizer_preset';

  static const Duration _debounce = Duration(milliseconds: 120);

  Future<void>? _restoring;
  Timer? _pending;

  @override
  EqualizerState build() {
    _restoring = _restore();
    ref.onDispose(() {
      _pending?.cancel();
    });
    return const EqualizerState();
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final restored = EqualizerState(
        enabled: prefs.getBool(_enabledKey) ?? false,
        gains: EqualizerState.decodeGains(prefs.getString(_gainsKey)),
        preamp: (prefs.getDouble(_preampKey) ?? 0).clamp(
          equalizerMinPreamp,
          equalizerMaxPreamp,
        ),
        balance: (prefs.getDouble(_balanceKey) ?? 0).clamp(
          equalizerMinBalance,
          equalizerMaxBalance,
        ),
        presetName: prefs.getString(_presetKey) ?? EqualizerPresets.flat,
      );
      state = restored;
      await _applyToPlayer();
    } catch (error) {
      debugPrint('Equalizer: failed to restore settings: $error');
    }
  }

  /// Loads persisted settings if needed and re-applies them to the player.
  ///
  /// Called on startup, because a freshly created player starts with an empty
  /// filter chain.
  Future<void> refresh() async {
    await _restoring;
    await _applyToPlayer();
  }

  Future<void> _applyToPlayer() async {
    try {
      final handler = ref.read(audioHandlerProvider);
      await applyEqualizerToPlayer(handler.player, state);
    } catch (error) {
      debugPrint('Equalizer: player unavailable: $error');
    }
  }

  void _scheduleSync() {
    _pending?.cancel();
    _pending = Timer(_debounce, () async {
      await _persist();
      await _applyToPlayer();
    });
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final current = state;
      await prefs.setBool(_enabledKey, current.enabled);
      await prefs.setString(_gainsKey, current.encodeGains());
      await prefs.setDouble(_preampKey, current.preamp);
      await prefs.setDouble(_balanceKey, current.balance);
      await prefs.setString(_presetKey, current.presetName);
    } catch (error) {
      debugPrint('Equalizer: failed to persist settings: $error');
    }
  }

  void _update(EqualizerState next) {
    if (next == state) return;
    state = next;
    _scheduleSync();
  }

  void setEnabled(bool enabled) {
    _update(
      state.copyWith(
        enabled: enabled,
        // Re-enabling a preset-less setup keeps the preset label honest.
        presetName: state.presetName,
      ),
    );
  }

  void toggle() => setEnabled(!state.enabled);

  void setGain(int index, double gain) {
    _update(state.withGain(index, gain));
  }

  void setPreamp(double preamp) {
    _update(
      state.copyWith(
        preamp: preamp.clamp(equalizerMinPreamp, equalizerMaxPreamp),
      ),
    );
  }

  void setBalance(double balance) {
    _update(
      state.copyWith(
        balance: balance.clamp(equalizerMinBalance, equalizerMaxBalance),
      ),
    );
  }

  void applyPreset(String name) {
    final preset = EqualizerPresets.values[name];
    if (preset == null) return;
    _update(
      state.copyWith(gains: List<double>.from(preset), presetName: name),
    );
  }

  void reset() {
    _update(
      const EqualizerState(
        enabled: true,
        presetName: EqualizerPresets.flat,
      ),
    );
  }

  /// Clears balance and pre-amp only, leaving the band curves untouched.
  void resetBalance() {
    _update(state.copyWith(balance: 0, preamp: 0));
  }
}
