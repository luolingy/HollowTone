import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

/// Ten-band graphic equaliser plus a left/right channel balance control.
///
/// The audio chain is applied through libmpv's `af` property. media_kit's
/// bundled libmpv is built from a minimal FFmpeg (`media_kit_libs_*_audio`),
/// which ships exactly one libavfilter audio filter: `equalizer`. Everything
/// below is therefore expressed with that single filter:
///
///   * a band is `equalizer=f=<hz>:width_type=o:width=1:g=<dB>`;
///   * the pre-amp is the same biquad with a bandwidth of 30 octaves, which is
///     flat from ~20 Hz to above Nyquist (measured flat at 60 Hz/1 kHz/10 kHz);
///   * the balance control is that same wide biquad restricted to one channel
///     with `channels=FL` / `channels=FR` (measured: the other channel is left
///     bit-for-bit untouched).
///
/// `equalizer` only processes planar sample formats and the minimal build has
/// no `aresample`, so the chain must be prefixed with `format=floatp`.
const List<double> equalizerBandFrequencies = <double>[
  31,
  62,
  125,
  250,
  500,
  1000,
  2000,
  4000,
  8000,
  16000,
];

/// Bandwidth of the broadband gain biquad, in octaves.
///
/// At a centre of 1 kHz this places the -3 dB points roughly 15 octaves away,
/// so the whole audible range is attenuated equally.
const double _broadbandWidthOctaves = 30;

/// Centre of the broadband gain biquad. Irrelevant for the response, it only
/// has to sit inside the spectrum.
const double _broadbandCentre = 1000;

/// Maximum attenuation the balance control may apply to one channel.
const double _balanceFloorDb = -40;

const double equalizerMinGain = -12;
const double equalizerMaxGain = 12;
const double equalizerMinPreamp = -12;
const double equalizerMaxPreamp = 12;

/// 0 means centred, -1 shifts everything to the left, +1 to the right.
const double equalizerMinBalance = -1;
const double equalizerMaxBalance = 1;

class EqualizerState {
  const EqualizerState({
    this.enabled = false,
    this.gains = const <double>[
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
    ],
    this.preamp = 0,
    this.balance = 0,
    this.presetName = EqualizerPresets.flat,
  });

  final bool enabled;

  /// Per-band gain in dB, one entry per [equalizerBandFrequencies] entry.
  final List<double> gains;

  /// Broadband gain in dB, used to compensate the boost added by the bands.
  final double preamp;

  /// Left/right balance, see [equalizerMinBalance] / [equalizerMaxBalance].
  final double balance;

  /// Name of the last applied preset, or [EqualizerPresets.custom].
  final String presetName;

  bool get isNeutral =>
      gains.every((gain) => gain.abs() < 0.05) &&
      preamp.abs() < 0.05 &&
      balance.abs() < 0.01;

  /// Effective per-band gain, guaranteed to line up with the band list.
  double gainAt(int index) =>
      index >= 0 && index < gains.length ? gains[index] : 0;

  EqualizerState copyWith({
    bool? enabled,
    List<double>? gains,
    double? preamp,
    double? balance,
    String? presetName,
  }) {
    return EqualizerState(
      enabled: enabled ?? this.enabled,
      gains: gains ?? this.gains,
      preamp: preamp ?? this.preamp,
      balance: balance ?? this.balance,
      presetName: presetName ?? this.presetName,
    );
  }

  EqualizerState withGain(int index, double value) {
    final next = List<double>.from(gains);
    if (index < 0 || index >= next.length) return this;
    next[index] = value.clamp(equalizerMinGain, equalizerMaxGain);
    return copyWith(gains: next, presetName: EqualizerPresets.custom);
  }

  /// `a,b,c,…` form used for persistence.
  String encodeGains() => gains.map((gain) => gain.toStringAsFixed(1)).join(',');

  static List<double> decodeGains(String? raw) {
    final fallback = const EqualizerState().gains;
    if (raw == null || raw.isEmpty) return fallback;
    final parsed = raw
        .split(',')
        .map((part) => double.tryParse(part.trim()))
        .toList();
    if (parsed.length != equalizerBandFrequencies.length ||
        parsed.any((gain) => gain == null)) {
      return fallback;
    }
    return parsed
        .map((gain) => gain!.clamp(equalizerMinGain, equalizerMaxGain))
        .toList();
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! EqualizerState) return false;
    if (other.enabled != enabled ||
        other.preamp != preamp ||
        other.balance != balance ||
        other.presetName != presetName ||
        other.gains.length != gains.length) {
      return false;
    }
    for (var i = 0; i < gains.length; i++) {
      if (other.gains[i] != gains[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    enabled,
    preamp,
    balance,
    presetName,
    Object.hashAll(gains),
  );
}

/// Named gain sets. Values are dB per [equalizerBandFrequencies] band.
abstract final class EqualizerPresets {
  static const String flat = 'flat';
  static const String custom = 'custom';

  static const Map<String, List<double>> values = <String, List<double>>{
    flat: <double>[0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    'pop': <double>[-1.5, -1, 0, 2, 4, 4, 2, 0, -1, -1.5],
    'rock': <double>[5, 4, 3, 2, 0, -1, -0.5, 2, 4, 5],
    'jazz': <double>[4, 3, 1, 2, -2, -2, 0, 2, 3, 4],
    'classical': <double>[4, 3, 1, 0, 0, 0, -1, -1, 0, 3],
    'vocal': <double>[-2, -1, 0, 2, 5, 5, 3, 1, 0, -2],
    'bass': <double>[8, 7, 6, 4, 2, 0, 0, 0, 0, 0],
    'treble': <double>[0, 0, 0, 0, 0, 2, 4, 5, 6, 7],
    'electronic': <double>[5, 4, 1, 0, -2, 2, 1, 3, 5, 5],
  };

  /// Preset whose gains match [gains], or null when none does.
  static String? match(List<double> gains) {
    for (final entry in values.entries) {
      final preset = entry.value;
      if (preset.length != gains.length) continue;
      var same = true;
      for (var i = 0; i < gains.length; i++) {
        if ((preset[i] - gains[i]).abs() > 0.05) {
          same = false;
          break;
        }
      }
      if (same) return entry.key;
    }
    return null;
  }
}

/// Attenuation that produces [balance] when applied to one channel.
///
/// A linear pan law is used: at balance 0.5 the target channel sits 6 dB below
/// the other one, and full deflection is clamped at [_balanceFloorDb].
double balanceAttenuationDb(double balance) {
  final magnitude = (1 - balance.abs()).clamp(0.01, 1.0);
  final db = 20 * (math.log(magnitude) / math.ln10);
  final clamped = db < _balanceFloorDb ? _balanceFloorDb : db;
  // Quantise to the 0.01 dB that is actually written into the filter string,
  // so the floor is reported exactly instead of as -39.99999999999999.
  return (clamped * 100).roundToDouble() / 100;
}

String _wideGainFilter(double gainDb, {String? channels}) {
  final buffer = StringBuffer('equalizer=f=${_number(_broadbandCentre)}')
    ..write(':width_type=o:width=${_number(_broadbandWidthOctaves)}')
    ..write(':g=${_formatDb(gainDb)}');
  if (channels != null) buffer.write(':channels=$channels');
  return buffer.toString();
}

String _number(double value) {
  if (value == value.roundToDouble()) return value.toInt().toString();
  return value.toString();
}

String _formatDb(double value) {
  final text = value.toStringAsFixed(2);
  // "-0.00" would be a needless, misleading sign.
  return text == '-0.00' ? '0.00' : text;
}

/// Builds the libmpv `af` value for [state].
///
/// Returns an empty string when the equaliser is disabled or completely
/// neutral, which removes the filter chain from the audio path entirely.
String buildEqualizerFilterChain(EqualizerState state) {
  if (!state.enabled) return '';

  final filters = <String>[];

  if (state.preamp.abs() >= 0.05) {
    filters.add(_wideGainFilter(state.preamp));
  }

  for (var i = 0; i < equalizerBandFrequencies.length; i++) {
    final gain = state.gainAt(i);
    if (gain.abs() < 0.05) continue;
    filters.add(
      'equalizer=f=${_number(equalizerBandFrequencies[i])}'
      ':width_type=o:width=1:g=${_formatDb(gain)}',
    );
  }

  if (state.balance.abs() >= 0.01) {
    // A positive balance means the right side should dominate, so the left
    // channel is the one that gets pulled down.
    filters.add(
      _wideGainFilter(
        balanceAttenuationDb(state.balance),
        channels: state.balance > 0 ? 'FL' : 'FR',
      ),
    );
  }

  if (filters.isEmpty) return '';
  return 'format=floatp,lavfi=[${filters.join(',')}]';
}

/// Pushes [state] onto [player]'s audio filter chain.
///
/// Uses a dynamic call because `NativePlayer.setProperty` does not exist on the
/// web stub; there the call is skipped or silently ignored.
Future<void> applyEqualizerToPlayer(Player player, EqualizerState state) async {
  if (kIsWeb) return;
  final chain = buildEqualizerFilterChain(state);
  final dynamic platform = player.platform;
  if (platform == null) return;
  try {
    await platform.setProperty('af', chain);
  } catch (error) {
    debugPrint('Equalizer: failed to apply audio filter chain: $error');
  }
}
