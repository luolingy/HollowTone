import 'package:flutter_test/flutter_test.dart';
import 'package:voidmelody/logic/equalizer.dart';

void main() {
  group('chain building', () {
    test('disabled equaliser removes the filter chain entirely', () {
      const state = EqualizerState(
        enabled: false,
        gains: <double>[6, 6, 6, 6, 6, 6, 6, 6, 6, 6],
      );
      expect(buildEqualizerFilterChain(state), isEmpty);
    });

    test('enabled but neutral equaliser stays out of the audio path', () {
      expect(
        buildEqualizerFilterChain(const EqualizerState(enabled: true)),
        isEmpty,
      );
    });

    test('bands are produced with the planar format prefix libmpv needs', () {
      final chain = buildEqualizerFilterChain(
        const EqualizerState(enabled: true).withGain(5, 6),
      );

      expect(chain, startsWith('format=floatp,lavfi=['));
      expect(chain, endsWith(']'));
      // 1 kHz band, one octave wide, +6 dB.
      expect(
        chain,
        contains('equalizer=f=1000:width_type=o:width=1:g=6.00'),
      );
      // Untouched bands must not be emitted.
      expect(chain.contains('equalizer=f=31:'), isFalse);
      expect(chain.contains('equalizer=f=16000:'), isFalse);
    });

    test('pre-amp uses a single wide biquad covering the whole spectrum', () {
      final chain = buildEqualizerFilterChain(
        const EqualizerState(enabled: true, preamp: -6),
      );

      expect(chain, contains('equalizer=f=1000:width_type=o:width=30:g=-6.00'));
    });

    test('balance attenuates the opposite channel only', () {
      final right = buildEqualizerFilterChain(
        const EqualizerState(enabled: true, balance: 0.5),
      );
      // Right side louder -> the left channel is pulled down.
      expect(right, contains(':channels=FL'));
      expect(right, contains('g=-6.02'));
      expect(right.contains('channels=FR'), isFalse);

      final left = buildEqualizerFilterChain(
        const EqualizerState(enabled: true, balance: -0.5),
      );
      expect(left, contains(':channels=FR'));
      expect(left.contains('channels=FL'), isFalse);
    });

    test('full deflection is clamped instead of silencing a channel', () {
      final attenuation = balanceAttenuationDb(1);
      expect(attenuation, -40);
      expect(
        buildEqualizerFilterChain(
          const EqualizerState(enabled: true, balance: 1),
        ),
        contains('g=-40.00'),
      );
    });

    test('centred balance adds nothing', () {
      expect(
        buildEqualizerFilterChain(const EqualizerState(enabled: true)),
        isEmpty,
      );
      expect(balanceAttenuationDb(0), closeTo(0, 1e-9));
    });
  });

  group('state handling', () {
    test('gains round-trip through the persisted form', () {
      final state = const EqualizerState(enabled: true)
          .withGain(0, 3.5)
          .withGain(9, -2.5);
      final decoded = EqualizerState.decodeGains(state.encodeGains());

      expect(decoded.length, equalizerBandFrequencies.length);
      expect(decoded[0], 3.5);
      expect(decoded[9], -2.5);
    });

    test('corrupt persisted gains fall back to a flat curve', () {
      expect(EqualizerState.decodeGains('1,2,3').every((g) => g == 0), isTrue);
      expect(EqualizerState.decodeGains(null).every((g) => g == 0), isTrue);
      expect(
        EqualizerState.decodeGains('a,b,c,d,e,f,g,h,i,j').every((g) => g == 0),
        isTrue,
      );
    });

    test('gains are clamped to the supported range', () {
      final state = const EqualizerState().withGain(0, 99).withGain(1, -99);
      expect(state.gains[0], equalizerMaxGain);
      expect(state.gains[1], equalizerMinGain);
    });

    test('editing a band marks the curve as custom', () {
      expect(
        const EqualizerState().withGain(3, 2).presetName,
        EqualizerPresets.custom,
      );
    });

    test('presets match back to their own name', () {
      for (final entry in EqualizerPresets.values.entries) {
        expect(EqualizerPresets.match(entry.value), entry.key);
      }
      expect(
        EqualizerPresets.match(const <double>[1, 2, 3, 4, 5, 6, 7, 8, 9, 10]),
        isNull,
      );
    });

    test('every preset has one gain per band and stays in range', () {
      for (final preset in EqualizerPresets.values.values) {
        expect(preset.length, equalizerBandFrequencies.length);
        for (final gain in preset) {
          expect(gain, inInclusiveRange(equalizerMinGain, equalizerMaxGain));
        }
      }
    });
  });
}
