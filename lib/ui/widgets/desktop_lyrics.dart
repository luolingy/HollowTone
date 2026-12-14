import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:voidmelody/logic/lyrics_parser.dart';
import 'package:voidmelody/providers/audio_provider.dart';
import 'package:window_manager/window_manager.dart';

bool _open = false;

Future<void> showDesktopLyrics(BuildContext context, Player player) async {
  if (_open) return;
  _open = true;
  try {
    final maximized = await windowManager.isMaximized();
    final pinned = await windowManager.isAlwaysOnTop();
    if (!context.mounted) return;
    // Opaque removes the shell from the render tree. The route itself paints
    // no background, letting the transparent native window show through.
    final route = PageRouteBuilder<void>(
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
      pageBuilder: (_, _, _) => _DesktopLyrics(player: player),
    );
    final closed = Navigator.of(context, rootNavigator: true).push(route);
    Rect? bounds;
    try {
      if (maximized) await windowManager.unmaximize();
      bounds = await windowManager.getBounds();
      await windowManager.setMinimumSize(const Size(380, 116));
      await windowManager.setBounds(
        Rect.fromCenter(
          center: bounds.center,
          width: bounds.width.clamp(380.0, 960.0),
          height: 140,
        ),
      );
      await windowManager.setAlwaysOnTop(true);
      await closed;
    } finally {
      if (route.isActive) route.navigator?.removeRoute(route);
      await windowManager.setAlwaysOnTop(pinned);
      await windowManager.setMinimumSize(const Size(400, 500));
      if (bounds != null) await windowManager.setBounds(bounds);
      if (maximized) await windowManager.maximize();
    }
  } finally {
    _open = false;
  }
}

const _shadow = [
  Shadow(color: Color(0xFF07171D), offset: Offset(0, 1), blurRadius: 3),
  Shadow(color: Color(0xEE07171D), offset: Offset(0, 2), blurRadius: 6),
];
const _accent = Color(0xFF75F4ED);

class _DesktopLyrics extends HookConsumerWidget {
  const _DesktopLyrics({required this.player});
  final Player player;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final track = ref.watch(currentTrackProvider);
    final raw = track?.lyrics;
    final lines = useMemoized(() {
      if (raw != null) {
        try {
          final data = LyricsData.fromJsonString(raw);
          if (data.type == 'timed') {
            return data.lines.where((line) => line.timeMs != null).toList();
          }
        } catch (_) {
          // A malformed import should not disable playback controls.
        }
      }
      return const <LyricsLine>[];
    }, [raw]);
    final offset = track?.lyricsOffset ?? 0;
    // Karaoke state: which line is being sung and how far into it we are.
    final frame = useValueNotifier<LyricFrame>((index: -1, progress: 0));
    useEffect(() {
      void apply(Duration pos) {
        final ms = pos.inMilliseconds + offset;
        final index = lyricIndex(lines, ms);
        var progress = 0.0;
        if (index >= 0) {
          final start = lines[index].timeMs!;
          final end = index + 1 < lines.length
              ? lines[index + 1].timeMs!
              : start + 4000;
          if (end > start) {
            progress = ((ms - start) / (end - start)).clamp(0.0, 1.0);
          }
        }
        frame.value = (index: index, progress: progress);
      }

      apply(player.state.position);
      final sub = player.stream.position.listen(apply);
      return sub.cancel;
    }, [player, lines, offset]);
    void close() => Navigator.of(context).pop();
    Widget button(
      String label,
      IconData icon,
      VoidCallback action, {
      bool primary = false,
    }) => IconButton(
      tooltip: label.tr(),
      onPressed: action,
      icon: Icon(
        icon,
        color: primary ? _accent : Colors.white,
        shadows: _shadow,
      ),
      iconSize: primary ? 32 : 25,
    );
    return Material(
      type: MaterialType.transparency,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): close,
          const SingleActivator(LogicalKeyboardKey.space): player.playOrPause,
          const SingleActivator(LogicalKeyboardKey.bracketLeft):
              player.previous,
          const SingleActivator(LogicalKeyboardKey.bracketRight): player.next,
          const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
              player.setVolume((player.state.volume + 10).clamp(0, 100)),
          const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
              player.setVolume((player.state.volume - 10).clamp(0, 100)),
        },
        child: Focus(
          autofocus: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: (_) => windowManager.startDragging(),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    button(
                      'previousTrack',
                      Icons.skip_previous_rounded,
                      player.previous,
                    ),
                    StreamBuilder<bool>(
                      stream: player.stream.playing,
                      initialData: player.state.playing,
                      builder: (_, snapshot) {
                        final playing = snapshot.data ?? false;
                        return button(
                          playing ? 'pause' : 'play',
                          playing
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          player.playOrPause,
                          primary: true,
                        );
                      },
                    ),
                    button('nextTrack', Icons.skip_next_rounded, player.next),
                    const SizedBox(width: 12),
                    button(
                      'exitDesktopLyrics',
                      Icons.close_fullscreen_rounded,
                      close,
                    ),
                  ],
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: ValueListenableBuilder<LyricFrame>(
                      valueListenable: frame,
                      builder: (_, state, _) {
                        final i = state.index;
                        final title = [track?.title, track?.artist]
                            .whereType<String>()
                            .where((s) => s.isNotEmpty)
                            .join(' · ');
                        if (lines.isEmpty) {
                          return LyricPair(
                            leftIndex: -1,
                            left: title.isEmpty
                                ? 'noMediaSelected'.tr()
                                : title,
                            rightIndex: -2,
                            right: 'noTimedLyrics'.tr(),
                            activeLeft: true,
                            progress: 0,
                          );
                        }
                        // The two slots advance independently: the left page
                        // turns when playback reaches the right line, and the
                        // right page turns when playback reaches the left
                        // line. So only one slot flips per line change.
                        final index = i < 0 ? 0 : i;
                        final activeLeft = index.isEven;
                        final leftIndex = activeLeft ? index : index + 1;
                        final rightIndex = activeLeft ? index + 1 : index;
                        return LyricPair(
                          leftIndex: leftIndex,
                          left: i < 0
                              ? title
                              : leftIndex < lines.length
                              ? lines[leftIndex].text
                              : '',
                          rightIndex: rightIndex,
                          right: rightIndex < lines.length
                              ? lines[rightIndex].text
                              : null,
                          activeLeft: activeLeft,
                          progress: state.progress,
                        );
                      },
                    ),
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

int lyricIndex(List<LyricsLine> lines, int ms) {
  var low = 0;
  var high = lines.length;
  while (low < high) {
    final mid = (low + high) ~/ 2;
    if (lines[mid].timeMs! <= ms) {
      low = mid + 1;
    } else {
      high = mid;
    }
  }
  return low - 1;
}

typedef LyricFrame = ({int index, double progress});

/// Two lyric slots that page independently. Each slot animates only when its
/// own line changes, so reaching the right line flips the left slot and
/// reaching the left line flips the right slot. The line being sung fills with
/// [_accent] from left to right.
class LyricPair extends StatelessWidget {
  const LyricPair({
    super.key,
    required this.leftIndex,
    required this.left,
    required this.rightIndex,
    this.right,
    required this.activeLeft,
    required this.progress,
  });

  /// Identity of each slot's content; a change animates only that slot.
  final int leftIndex;
  final int rightIndex;
  final String left;
  final String? right;
  final bool activeLeft;

  /// Progress of the line currently being sung, 0..1.
  final double progress;

  @override
  Widget build(BuildContext context) {
    final row = Row(
      children: [
        Expanded(child: _slot(context, leftIndex, left, activeLeft)),
        if (right != null) ...[
          const SizedBox(width: 24),
          Expanded(child: _slot(context, rightIndex, right!, !activeLeft)),
        ],
      ],
    );
    if (MediaQuery.disableAnimationsOf(context)) return row;
    return row;
  }

  Widget _slot(BuildContext context, int identity, String text, bool active) {
    final line = _line(text, active);
    if (MediaQuery.disableAnimationsOf(context)) return line;
    return ClipRect(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 320),
        transitionBuilder: _roll,
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.center,
          children: [...previous, if (current != null) current],
        ),
        child: KeyedSubtree(key: ValueKey(identity), child: line),
      ),
    );
  }

  Widget _line(String text, bool active) {
    final base = TextStyle(
      fontSize: active ? 30 : 26,
      fontWeight: active ? FontWeight.w800 : FontWeight.w600,
      color: active ? _accent : Colors.white.withValues(alpha: 0.55),
      shadows: _shadow,
    );
    final child = Text(
      text,
      maxLines: 1,
      softWrap: false,
      textAlign: TextAlign.center,
      style: base,
    );
    return Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: active && progress > 0 && progress < 1
            // Fill the sung part; the rest stays dim so the singer can
            // read ahead.
            ? ShaderMask(
                blendMode: BlendMode.srcIn,
                shaderCallback: (bounds) => LinearGradient(
                  colors: [_accent, Colors.white.withValues(alpha: 0.5)],
                  stops: [progress, progress],
                ).createShader(bounds),
                child: child,
              )
            : child,
      ),
    );
  }

  static Widget _roll(Widget child, Animation<double> animation) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
    );
    return AnimatedBuilder(
      animation: curved,
      child: child,
      builder: (_, content) {
        final entering = animation.status != AnimationStatus.reverse;
        final t = curved.value;
        return FadeTransition(
          opacity: curved,
          child: FractionalTranslation(
            translation: Offset(0, (entering ? 1 - t : t - 1) * 0.9),
            child: content,
          ),
        );
      },
    );
  }
}
