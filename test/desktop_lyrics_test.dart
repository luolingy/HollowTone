import 'dart:async';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:voidmelody/data/db.dart' as db;
import 'package:voidmelody/ui/screens/player_screen.dart';
import 'package:voidmelody/providers/settings_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voidmelody/logic/lyrics_parser.dart';
import 'package:voidmelody/ui/widgets/desktop_lyrics.dart';

class _Stream extends Fake implements PlayerStream {
  final ticks = StreamController<Duration>.broadcast(sync: true);
  @override
  Stream<Duration> get position => ticks.stream;
}

class _Player extends Fake implements Player {
  @override
  final _Stream stream = _Stream();
  @override
  PlayerState state = PlayerState();
  void advance(int seconds) {
    state = PlayerState(position: Duration(seconds: seconds));
    stream.ticks.add(state.position);
  }
}

void main() {
  testWidgets('slots page independently and the sung slot fills', (
    tester,
  ) async {
    Widget pair(int li, int ri, bool left, double progress) => MaterialApp(
      home: LyricPair(
        leftIndex: li,
        left: 'L$li',
        rightIndex: ri,
        right: 'R$ri',
        activeLeft: left,
        progress: progress,
      ),
    );
    Color colorOf(WidgetTester t, String text) =>
        (t.widget<Text>(find.text(text)).style!.color)!;

    // Line 0 on the left, line 1 previewed on the right.
    await tester.pumpWidget(pair(0, 1, true, 0.5));
    expect(find.text('L0'), findsOneWidget);
    expect(find.text('R1'), findsOneWidget);
    expect(colorOf(tester, 'L0'), isNot(colorOf(tester, 'R1')));

    // Line 1 is sung: only the left slot pages, the right slot stays put.
    final rightX = tester.getCenter(find.text('R1')).dx;
    await tester.pumpWidget(pair(2, 1, false, 0.4));
    await tester.pump(const Duration(milliseconds: 160));
    await tester.pumpAndSettle();
    expect(find.text('L0'), findsNothing);
    expect(find.text('L2'), findsOneWidget);
    expect(find.text('R1'), findsOneWidget);
    expect(tester.getCenter(find.text('R1')).dx, closeTo(rightX, 1));
    expect(colorOf(tester, 'R1'), isNot(colorOf(tester, 'L2')));

    // Line 2 is sung: the right slot pages now, the left slot stays put.
    final leftX = tester.getCenter(find.text('L2')).dx;
    await tester.pumpWidget(pair(2, 3, true, 0.6));
    await tester.pump(const Duration(milliseconds: 160));
    await tester.pumpAndSettle();
    expect(find.text('R1'), findsNothing);
    expect(find.text('R3'), findsOneWidget);
    expect(tester.getCenter(find.text('L2')).dx, closeTo(leftX, 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('both slots receive a real fill shader', (tester) async {
    for (final activeLeft in [true, false]) {
      await tester.pumpWidget(
        MaterialApp(
          home: LyricPair(
            leftIndex: 0,
            left: 'LEFT',
            rightIndex: 1,
            right: 'RIGHT',
            activeLeft: activeLeft,
            progress: 0.5,
          ),
        ),
      );
      final masks = tester.widgetList<ShaderMask>(find.byType(ShaderMask));
      expect(masks, hasLength(1));
      final sung = activeLeft ? 'LEFT' : 'RIGHT';
      expect(
        find.descendant(of: find.byType(ShaderMask), matching: find.text(sung)),
        findsOneWidget,
      );
    }
  });

  testWidgets('fan and flat views animate independently across mode changes', (
    tester,
  ) async {
    final player = _Player();
    addTearDown(player.stream.ticks.close);
    final lyrics = LyricsData(
      type: 'timed',
      lines: List.generate(
        40,
        (i) => LyricsLine(timeMs: i * 1000, text: 'line$i'),
      ),
    );
    final track = db.Track(
      id: 1,
      title: 'Test',
      path: 'test',
      lyricsOffset: 0,
      addedAt: DateTime.now(),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          lyricsModeProvider.overrideWithBuild(
            (ref, notifier) => LyricsMode.auto,
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: TimedLyricsView(lyrics: lyrics, player: player, track: track),
          ),
        ),
      ),
    );
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final width in [960.0, 600.0, 960.0]) {
      await tester.binding.setSurfaceSize(Size(width, 380));
      await tester.pumpAndSettle();
      final i = player.state.position.inSeconds + 1;
      final target = find.text('line$i');
      final before = tester.getCenter(target).dy;
      player.advance(i);
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final during = tester.getCenter(target).dy;
      await tester.pumpAndSettle();
      expect(during, lessThan(before));
      expect(tester.getCenter(target).dy, lessThan(during));
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox());
    expect(player.stream.ticks.hasListener, isFalse);
  });
  test('lyrics follow timestamps, including backwards seeks and intro', () {
    final lines = LyricsParser.parseLrc('[00:01.00]A\n[00:02.00]B').lines;
    expect(lyricIndex([], 0), -1);
    expect(lyricIndex(lines, 999), -1);
    expect(lyricIndex(lines, 2000), 1);
    expect(lyricIndex(lines, 1000), 0);
    expect(lyricIndex(lines, 3000), 1);
  });

  testWidgets('two lines share a row and the last line centers', (
    tester,
  ) async {
    const first = '雨停以后沿着海岸走向远方';
    const second = '等风吹过';
    for (final width in [380.0, 960.0]) {
      await tester.binding.setSurfaceSize(Size(width, 116));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        const MaterialApp(
          home: LyricPair(
            leftIndex: 0,
            left: first,
            rightIndex: 1,
            right: second,
            activeLeft: true,
            progress: 0,
          ),
        ),
      );
      final left = tester.getRect(find.text(first));
      final right = tester.getRect(find.text(second));
      expect(left.right, lessThan(right.left));
      expect(left.center.dy, closeTo(right.center.dy, 1));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(
        const MaterialApp(
          home: LyricPair(
            leftIndex: 0,
            left: second,
            rightIndex: 1,
            activeLeft: true,
            progress: 0,
          ),
        ),
      );
      expect(tester.getCenter(find.text(second)).dx, closeTo(width / 2, 1));
    }
  });
}
