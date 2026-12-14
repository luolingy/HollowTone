import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:voidmelody/logic/equalizer.dart';
import 'package:voidmelody/providers/equalizer_provider.dart';

/// Opens the equaliser / channel balance panel.
Future<void> showEqualizerPanel(BuildContext context) {
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (_) => const EqualizerDialog(),
  );
}

class EqualizerDialog extends ConsumerWidget {
  const EqualizerDialog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final eq = ref.watch(equalizerProvider);
    final notifier = ref.read(equalizerProvider.notifier);

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640, maxHeight: 680),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Header(onClose: () => Navigator.of(context).pop()),
            const Divider(height: 1),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _MasterSwitch(
                      enabled: eq.enabled,
                      onChanged: notifier.setEnabled,
                    ),
                    const SizedBox(height: 8),
                    AnimatedOpacity(
                      duration: const Duration(milliseconds: 150),
                      opacity: eq.enabled ? 1 : 0.45,
                      child: IgnorePointer(
                        ignoring: !eq.enabled,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 8),
                            _SectionLabel(text: 'preset'.tr()),
                            const SizedBox(height: 8),
                            _PresetChips(
                              active: eq.presetName,
                              onSelected: notifier.applyPreset,
                            ),
                            const SizedBox(height: 20),
                            _BandSection(state: eq, onChanged: notifier.setGain),
                            const SizedBox(height: 20),
                            _SliderRow(
                              icon: Symbols.volume_up,
                              label: 'preamp'.tr(),
                              value: _formatDb(eq.preamp),
                              hint: 'preampHint'.tr(),
                              child: Slider(
                                value: eq.preamp,
                                min: equalizerMinPreamp,
                                max: equalizerMaxPreamp,
                                divisions:
                                    ((equalizerMaxPreamp -
                                                equalizerMinPreamp) *
                                            2)
                                        .round(),
                                onChanged: notifier.setPreamp,
                              ),
                            ),
                            const SizedBox(height: 12),
                            _BalanceRow(
                              value: eq.balance,
                              onChanged: notifier.setBalance,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Row(
                children: [
                  TextButton.icon(
                    onPressed: notifier.reset,
                    icon: const Icon(Symbols.restart_alt, size: 18),
                    label: Text('resetEqualizer'.tr()),
                  ),
                  const Spacer(),
                  FilledButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text('done'.tr()),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 8, 14),
      child: Row(
        children: [
          const Icon(Symbols.equalizer, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'equalizer'.tr(),
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          IconButton(
            onPressed: onClose,
            icon: const Icon(Symbols.close, size: 20),
            visualDensity: VisualDensity.compact,
            tooltip: 'close'.tr(),
          ),
        ],
      ),
    );
  }
}

class _MasterSwitch extends StatelessWidget {
  const _MasterSwitch({required this.enabled, required this.onChanged});

  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text('equalizerEnabled'.tr()),
      subtitle: Text(
        'equalizerDescription'.tr(),
        style: Theme.of(context).textTheme.bodySmall,
      ),
      value: enabled,
      onChanged: onChanged,
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: Theme.of(context).textTheme.labelLarge?.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
  }
}

class _PresetChips extends StatelessWidget {
  const _PresetChips({required this.active, required this.onSelected});

  final String active;
  final ValueChanged<String> onSelected;

  static const Map<String, String> _labels = <String, String>{
    EqualizerPresets.flat: 'eqPresetFlat',
    'pop': 'eqPresetPop',
    'rock': 'eqPresetRock',
    'jazz': 'eqPresetJazz',
    'classical': 'eqPresetClassical',
    'vocal': 'eqPresetVocal',
    'bass': 'eqPresetBass',
    'treble': 'eqPresetTreble',
    'electronic': 'eqPresetElectronic',
  };

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: _labels.entries.map((entry) {
        final selected = entry.key == active;
        return ChoiceChip(
          label: Text(entry.value.tr()),
          selected: selected,
          onSelected: (_) => onSelected(entry.key),
          visualDensity: VisualDensity.compact,
        );
      }).toList(),
    );
  }
}

class _BandSection extends StatelessWidget {
  const _BandSection({required this.state, required this.onChanged});

  final EqualizerState state;
  final void Function(int index, double gain) onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _SectionLabel(text: 'eqBands'.tr()),
            const Spacer(),
            Text(
              '${equalizerMinGain.round()} / ${equalizerMaxGain.round()} dB',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        const SizedBox(height: 4),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < equalizerBandFrequencies.length; i++)
                _BandSlider(
                  frequency: equalizerBandFrequencies[i],
                  gain: state.gainAt(i),
                  onChanged: (gain) => onChanged(i, gain),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _BandSlider extends StatelessWidget {
  const _BandSlider({
    required this.frequency,
    required this.gain,
    required this.onChanged,
  });

  final double frequency;
  final double gain;
  final ValueChanged<double> onChanged;

  String get _frequencyLabel {
    if (frequency >= 1000) {
      final k = frequency / 1000;
      return '${k == k.roundToDouble() ? k.round() : k}k';
    }
    return frequency.round().toString();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final active = gain.abs() >= 0.05;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 18,
            child: Text(
              _formatDb(gain),
              style: theme.textTheme.labelSmall?.copyWith(
                color: active
                    ? theme.colorScheme.primary
                    : theme.colorScheme.onSurfaceVariant,
                fontWeight: active ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
          SizedBox(
            height: 160,
            width: 34,
            child: RotatedBox(
              quarterTurns: 3,
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 3,
                  overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 6,
                  ),
                ),
                child: Slider(
                  value: gain.clamp(equalizerMinGain, equalizerMaxGain),
                  min: equalizerMinGain,
                  max: equalizerMaxGain,
                  divisions:
                      ((equalizerMaxGain - equalizerMinGain) * 2).round(),
                  onChanged: onChanged,
                ),
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            _frequencyLabel,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.child,
    this.hint,
  });

  final IconData icon;
  final String label;
  final String value;
  final String? hint;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 18, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(width: 8),
            Text(label, style: theme.textTheme.labelLarge),
            const Spacer(),
            Text(
              value,
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.primary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        child,
        if (hint != null)
          Text(
            hint!,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }
}

class _BalanceRow extends StatelessWidget {
  const _BalanceRow({required this.value, required this.onChanged});

  final double value;
  final ValueChanged<double> onChanged;

  String get _readout {
    if (value.abs() < 0.01) return 'balanceCenter'.tr();
    final percent = (value.abs() * 100).round();
    final side = value < 0 ? 'leftChannel'.tr() : 'rightChannel'.tr();
    return '$side $percent%';
  }

  IconData get _icon {
    if (value.abs() < 0.01) return Symbols.swap_horiz;
    return value < 0 ? Symbols.arrow_left : Symbols.arrow_right;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(_icon, size: 18, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(width: 8),
            Text('balance'.tr(), style: theme.textTheme.labelLarge),
            const Spacer(),
            Text(
              _readout,
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
          ],
        ),
        Row(
          children: [
            Text('L', style: theme.textTheme.labelMedium),
            Expanded(
              child: Slider(
                value: value.clamp(equalizerMinBalance, equalizerMaxBalance),
                min: equalizerMinBalance,
                max: equalizerMaxBalance,
                divisions: 20,
                label: _readout,
                onChanged: onChanged,
              ),
            ),
            Text('R', style: theme.textTheme.labelMedium),
          ],
        ),
      ],
    );
  }
}

String _formatDb(double value) {
  if (value.abs() < 0.05) return '0';
  final rounded = (value * 2).round() / 2;
  final sign = rounded > 0 ? '+' : '';
  final text = rounded == rounded.roundToDouble()
      ? rounded.round().toString()
      : rounded.toStringAsFixed(1);
  return '$sign$text';
}
