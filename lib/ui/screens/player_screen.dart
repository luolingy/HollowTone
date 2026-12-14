import 'package:easy_localization/easy_localization.dart';
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:drift/drift.dart' as drift;
import 'package:gap/gap.dart';
import 'package:voidmelody/data/db.dart' as db;
import 'package:voidmelody/data/track_repository.dart';

import 'package:voidmelody/logic/lrc_providers.dart';
import 'package:voidmelody/logic/lyrics_parser.dart';
import 'package:voidmelody/logic/metadata_service.dart';
import 'package:voidmelody/logic/online_metadata_service.dart';
import 'package:voidmelody/logic/window_helpers.dart';
import 'package:voidmelody/providers/audio_provider.dart';
import 'package:voidmelody/providers/db_provider.dart';
import 'package:voidmelody/providers/settings_provider.dart';
import 'package:voidmelody/ui/widgets/desktop_lyrics.dart';
import 'package:voidmelody/providers/lrc_fetcher_provider.dart';
import 'package:voidmelody/ui/widgets/mini_player.dart';
import 'package:voidmelody/ui/widgets/track_tile.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:media_kit/media_kit.dart';
import 'package:styled_widget/styled_widget.dart';
import 'package:super_sliver_list/super_sliver_list.dart';
import 'package:window_manager/window_manager.dart';

enum ViewMode { cover, lyrics, queue }

class PlayerScreen extends HookConsumerWidget {
  const PlayerScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final audioHandler = ref.watch(audioHandlerProvider);
    final player = audioHandler.player;

    // Use the default player screen setting from main settings provider
    final settingsAsync = ref.watch(settingsProvider);
    final defaultPlayerScreen = settingsAsync.maybeWhen(
      data: (settings) => settings.defaultPlayerScreen,
      orElse: () => null, // Return null when loading/error
    );
    final viewMode = useState<ViewMode>(ViewMode.cover); // Start with cover
    // Update viewMode when defaultPlayerScreen setting is loaded
    useEffect(() {
      if (defaultPlayerScreen != null) {
        final newViewMode = switch (defaultPlayerScreen) {
          DefaultPlayerScreen.cover => ViewMode.cover,
          DefaultPlayerScreen.lyrics => ViewMode.lyrics,
          DefaultPlayerScreen.queue => ViewMode.queue,
        };
        viewMode.value = newViewMode;
      }
      return null;
    }, [defaultPlayerScreen]);
    final isMobile = MediaQuery.sizeOf(context).width <= 800;

    return StreamBuilder<Playlist>(
      stream: player.stream.playlist,
      initialData: player.state.playlist,
      builder: (context, snapshot) {
        final index = snapshot.data?.index ?? 0;
        final medias = snapshot.data?.medias ?? [];
        if (medias.isEmpty || index < 0 || index >= medias.length) {
          return Center(child: Text('noMediaSelected'.tr()));
        }
        final media = medias[index];

        final currentMetadata = ref.watch(currentTrackMetadataProvider);

        // Build blurred background if cover art is available
        Widget? background;
        final artBytes = currentMetadata?.artBytes;
        if (artBytes != null) {
          background = Positioned.fill(
            child: RepaintBoundary(
              child: Stack(
                children: [
                  Container(
                    decoration: BoxDecoration(
                      image: DecorationImage(
                        // Heavily blurred anyway - decode a small version.
                        image: ResizeImage(
                          MemoryImage(artBytes),
                          width: 256,
                          allowUpscaling: false,
                        ),
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                  BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 50, sigmaY: 50),
                    child: Container(
                      color: Theme.of(
                        context,
                      ).colorScheme.surface.withValues(alpha: 0.6),
                    ),
                  ),
                ],
              ),
            ),
          );
        } else {
          background = null;
        }

        final devicePadding = MediaQuery.paddingOf(context);

        return Focus(
          autofocus: true,
          onKeyEvent: (node, event) {
            if (event is KeyDownEvent) {
              switch (event.logicalKey) {
                case LogicalKeyboardKey.space:
                  if (player.state.playing) {
                    player.pause();
                  } else {
                    player.play();
                  }
                  return KeyEventResult.handled;
                case LogicalKeyboardKey.bracketLeft:
                  player.previous();
                  return KeyEventResult.handled;
                case LogicalKeyboardKey.bracketRight:
                  player.next();
                  return KeyEventResult.handled;
                case LogicalKeyboardKey.escape:
                  Navigator.of(context).pop();
                  return KeyEventResult.handled;
                case LogicalKeyboardKey.arrowUp:
                  player.setVolume(
                    (player.state.volume + 10).clamp(0, 100),
                  ); // Increase volume
                  return KeyEventResult.handled;
                case LogicalKeyboardKey.arrowDown:
                  player.setVolume(
                    (player.state.volume - 10).clamp(0, 100),
                  ); // Decrease volume
                  return KeyEventResult.handled;
                default:
                  return KeyEventResult.ignored;
              }
            }
            return KeyEventResult.ignored;
          },
          child: Scaffold(
            body: ClipRect(
              child: Stack(
                children: [
                  ...background != null ? [background] : [],
                  // Drag area for desktop platforms
                  if (isDesktopPlatform())
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      height: devicePadding.top + 60,
                      child: GestureDetector(
                        onPanStart: (details) => windowManager.startDragging(),
                        child: Container(color: Colors.transparent),
                      ),
                    ),
                  Builder(
                    builder: (context) {
                      if (isMobile) {
                        return Padding(
                          padding: EdgeInsets.only(
                            top:
                                devicePadding.top +
                                40 +
                                (isDesktopPlatform() ? 28 : 0),
                          ),
                          child: _MobileLayout(
                            player: player,
                            viewMode: viewMode,
                            media: media,
                            trackPath: media.uri,
                          ),
                        );
                      } else {
                        return _DesktopLayout(
                          player: player,
                          viewMode: viewMode,
                          media: media,
                          trackPath: media.uri,
                        );
                      }
                    },
                  ),
                  // IconButton
                  Positioned(
                    top:
                        devicePadding.top + 16 + (isDesktopPlatform() ? 28 : 0),
                    left: 16,
                    child: IconButton(
                      icon: const Icon(Symbols.keyboard_arrow_down),
                      onPressed: () => Navigator.of(context).pop(),
                      padding: EdgeInsets.zero,
                      iconSize: 24,
                    ),
                  ),
                  _ViewToggleButton(viewMode: viewMode),
                  if (isDesktopPlatform())
                    Positioned(
                      top: devicePadding.top + 44,
                      right: 64,
                      child: IconButton(
                        tooltip: 'desktopLyrics'.tr(),
                        icon: const Icon(Symbols.closed_caption),
                        onPressed: () => showDesktopLyrics(context, player),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _MobileLayout extends HookConsumerWidget {
  final Player player;
  final ValueNotifier<ViewMode> viewMode;
  final Media media;
  final String trackPath;

  const _MobileLayout({
    required this.player,
    required this.viewMode,
    required this.media,
    required this.trackPath,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentMetadata = ref.watch(currentTrackMetadataProvider);

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      child: switch (viewMode.value) {
        ViewMode.cover => _CoverView(
          key: const ValueKey('cover'),
          player: player,
          currentMetadata: currentMetadata,
          media: media,
          trackPath: trackPath,
        ).padding(bottom: MediaQuery.paddingOf(context).bottom),
        ViewMode.lyrics => _LyricsView(
          key: const ValueKey('lyrics'),
          player: player,
        ),
        ViewMode.queue => _QueueView(
          key: const ValueKey('queue'),
          player: player,
        ),
      },
    );
  }
}

class _PlayerCoverControlsPanel extends StatelessWidget {
  final Player player;
  final TrackMetadata? currentMetadata;
  final Media media;
  final String trackPath;

  const _PlayerCoverControlsPanel({
    required this.player,
    required this.currentMetadata,
    required this.media,
    required this.trackPath,
  });

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: math.min(480, MediaQuery.sizeOf(context).width * 0.4),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(32.0),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 400),
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: _PlayerCoverArt(currentMetadata: currentMetadata),
                  ),
                ),
              ),
            ),
          ),
          _PlayerControls(
            player: player,
            currentMetadata: currentMetadata,
            media: media,
            trackPath: trackPath,
          ),
          const SizedBox(height: 32),
        ],
      ),
    );
  }
}

class _DesktopLayout extends HookConsumerWidget {
  final Player player;
  final ValueNotifier<ViewMode> viewMode;
  final Media media;
  final String trackPath;

  const _DesktopLayout({
    required this.player,
    required this.viewMode,
    required this.media,
    required this.trackPath,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentMetadata = ref.watch(currentTrackMetadataProvider);

    // Instant view swap: cross-fading two heavy views doubles layout/raster
    // load during the transition and makes switching feel laggy.
    return switch (viewMode.value) {
      ViewMode.cover => Center(
        key: const ValueKey('cover'),
        child: _PlayerCoverControlsPanel(
          player: player,
          currentMetadata: currentMetadata,
          media: media,
          trackPath: trackPath,
        ),
      ),
      ViewMode.lyrics => Stack(
        key: const ValueKey('lyrics'),
        children: [
          // Left Side: Cover + Controls
          Positioned.fill(
            child: Row(
              children: [
                Expanded(
                  child: Center(
                    child: _PlayerCoverControlsPanel(
                      player: player,
                      currentMetadata: currentMetadata,
                      media: media,
                      trackPath: trackPath,
                    ),
                  ),
                ),
                Expanded(child: const SizedBox.shrink()),
              ],
            ),
          ),
          // Overlaid Lyrics on the right
          Positioned(
            right: 0,
            top: 0,
            bottom: 0,
            width: MediaQuery.sizeOf(context).width * 0.6,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: _PlayerLyrics(player: player),
            ),
          ),
        ],
      ),
      ViewMode.queue => Stack(
        key: const ValueKey('queue'),
        children: [
          // Left Side: Cover + Controls
          Positioned.fill(
            child: Row(
              children: [
                Expanded(
                  child: Center(
                    child: _PlayerCoverControlsPanel(
                      player: player,
                      currentMetadata: currentMetadata,
                      media: media,
                      trackPath: trackPath,
                    ),
                  ),
                ),
                Expanded(child: const SizedBox.shrink()),
              ],
            ),
          ),
          // Overlaid Queue on the right
          Positioned(
            right: 0,
            top: 0,
            bottom: 0,
            width: MediaQuery.sizeOf(context).width * 0.5,
            child: _QueueView(player: player).padding(right: 64),
          ),
        ],
      ),
    };
  }
}

class _CoverView extends StatelessWidget {
  final Player player;
  final TrackMetadata? currentMetadata;
  final Media media;
  final String trackPath;

  const _CoverView({
    super.key,
    required this.player,
    required this.currentMetadata,
    required this.media,
    required this.trackPath,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 40),
      child: Column(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 32),
              child: Center(
                child: _PlayerCoverArt(currentMetadata: currentMetadata),
              ),
            ),
          ),
          _PlayerControls(
            player: player,
            currentMetadata: currentMetadata,
            media: media,
            trackPath: trackPath,
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

class _LyricsView extends StatelessWidget {
  final Player player;

  const _LyricsView({super.key, required this.player});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: _PlayerLyrics(player: player),
          ),
        ),
        MiniPlayer(enableTapToOpen: false),
      ],
    );
  }
}

class _PlayerCoverArt extends StatelessWidget {
  final TrackMetadata? currentMetadata;

  const _PlayerCoverArt({required this.currentMetadata});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: AspectRatio(
        aspectRatio: 1,
        child: Container(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainer,
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: Theme.of(
                  context,
                ).colorScheme.shadow.withValues(alpha: 0.3),
                blurRadius: 20,
                offset: const Offset(0, 10),
              ),
            ],
            image: () {
              final artBytes = currentMetadata?.artBytes;
              return artBytes != null
                  ? DecorationImage(
                      image: ResizeImage(
                        MemoryImage(artBytes),
                        width: 1024,
                        allowUpscaling: false,
                      ),
                      fit: BoxFit.cover,
                    )
                  : null;
            }(),
          ),
          child: currentMetadata?.artBytes == null
              ? Center(
                  child: Icon(
                    Symbols.music_note,
                    size: 80,
                    color: Theme.of(
                      context,
                    ).colorScheme.onSurface.withValues(alpha: 0.7),
                  ),
                )
              : null,
        ),
      ),
    );
  }
}

class _PlayerLyrics extends HookConsumerWidget {
  final Player player;

  const _PlayerLyrics({required this.player});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Watch for current track data (including lyrics)
    final currentTrack = ref.watch(currentTrackProvider);

    // For now, skip metadata loading to avoid provider issues
    final AsyncValue<TrackMetadata> metadataAsync = AsyncValue.data(
      TrackMetadata(),
    );

    final lyricsFetcher = ref.watch(lyricsFetcherProvider);
    final musixmatchProviderInstance = ref.watch(musixmatchProvider);
    final neteaseProviderInstance = ref.watch(neteaseProvider);
    final lrclibProviderInstance = ref.watch(lrclibProvider);

    // Simulate async behavior for compatibility
    if (currentTrack == null) {
      return const Center(child: CircularProgressIndicator());
    }

    // Convert CurrentTrackData to db.Track for compatibility
    final track = db.Track(
      id: currentTrack.id,
      title: currentTrack.title,
      artist: currentTrack.artist,
      album: currentTrack.album,
      path: currentTrack.path,
      lyrics: currentTrack.lyrics,
      lyricsOffset: currentTrack.lyricsOffset,
      duration: null,
      artUri: null,
      addedAt: DateTime.now(),
    );

    // Parse lyrics once per track; parent rebuilds (metadata/settings emits)
    // must not re-run the JSON decode every time.
    final parsedLyrics = useMemoized(() {
      final raw = track.lyrics;
      if (raw == null) return null;
      try {
        return LyricsData.fromJsonString(raw);
      } catch (_) {
        return null;
      }
    }, [track.id, track.lyrics]);

    return _buildLyricsContent(
      track,
      metadataAsync,
      ref,
      lyricsFetcher,
      musixmatchProviderInstance,
      neteaseProviderInstance,
      lrclibProviderInstance,
      context,
      parsedLyrics,
    );
  }

  void _showFetchLyricsDialog(
    BuildContext context,
    WidgetRef ref,
    db.Track track,
    String trackPath,
    dynamic metadataObj,
    musixmatchProvider,
    neteaseProvider,
    lrclibProvider,
  ) {
    showDialog(
      context: context,
      builder: (context) => _FetchLyricsDialog(
        track: track,
        trackPath: trackPath,
        metadataObj: metadataObj,
        ref: ref,
        musixmatchProvider: musixmatchProvider,
        neteaseProvider: neteaseProvider,
        lrclibProvider: lrclibProvider,
      ),
    );
  }

  Widget _buildLyricsContent(
    db.Track track,
    AsyncValue<TrackMetadata> metadataAsync,
    WidgetRef ref,
    dynamic lyricsFetcher,
    dynamic musixmatchProviderInstance,
    dynamic neteaseProviderInstance,
    dynamic lrclibProviderInstance,
    BuildContext context,
    LyricsData? parsedLyrics,
  ) {
    if (track.lyrics == null) {
      // Show fetch lyrics UI
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text('noLyricsAvailable'.tr()),
          const SizedBox(height: 16),

          if (lyricsFetcher.isLoading)
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: CircularProgressIndicator(),
            )
          else
            ElevatedButton.icon(
              icon: const Icon(Symbols.download),
              label: Text('fetchLyrics'.tr()),
              onPressed: () => _showFetchLyricsDialog(
                context,
                ref,
                track,
                track.path,
                metadataAsync.value,
                musixmatchProviderInstance,
                neteaseProviderInstance,
                lrclibProviderInstance,
              ),
            ),
        ],
      );
    }

    if (parsedLyrics == null) {
      // Lyrics exist but could not be parsed - fall back to plain text view
      // over the raw lines, mirroring the old catch-path behavior.
      return const SizedBox.shrink();
    }

    if (parsedLyrics.type == 'timed') {
      return TimedLyricsView(
        lyrics: parsedLyrics,
        player: player,
        track: track,
      );
    } else {
      // Plain text lyrics
      return ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: parsedLyrics.lines.length,
        itemBuilder: (context, index) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
              parsedLyrics.lines[index].text,
              style: Theme.of(context).textTheme.bodyLarge,
              textAlign: TextAlign.center,
            ),
          );
        },
      );
    }
  }
}

class _FetchLyricsDialog extends StatelessWidget {
  final db.Track track;
  final String trackPath;
  final dynamic metadataObj;
  final WidgetRef ref;
  final LrcProvider musixmatchProvider;
  final LrcProvider neteaseProvider;
  final LrcProvider lrclibProvider;

  const _FetchLyricsDialog({
    required this.track,
    required this.trackPath,
    required this.metadataObj,
    required this.ref,
    required this.musixmatchProvider,
    required this.neteaseProvider,
    required this.lrclibProvider,
  });

  @override
  Widget build(BuildContext context) {
    final metadata = metadataObj as TrackMetadata?;
    final searchTerm =
        '${metadata?.title ?? track.title} ${metadata?.artist ?? track.artist}'
            .trim();

    return AlertDialog(
      title: Text('fetchLyrics'.tr()),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          RichText(
            text: TextSpan(
              style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
              children: [
                TextSpan(
                  text: 'searchLyricsWith'.tr(
                    args: [searchTerm.split(' ').first],
                  ),
                ),
                TextSpan(
                  text: ' $searchTerm',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ],
            ),
          ),
          Text('whereToSearchLyrics'.tr()),
          Card(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  dense: true,
                  leading: const Icon(Symbols.library_music),
                  title: Text('musixmatch'.tr()),
                  shape: RoundedRectangleBorder(
                    borderRadius: const BorderRadius.all(Radius.circular(12)),
                  ),
                  onTap: () async {
                    Navigator.of(context).pop();
                    await ref
                        .read(lyricsFetcherProvider.notifier)
                        .fetchLyricsForTrack(
                          trackId: track.id,
                          searchTerm: searchTerm,
                          provider: musixmatchProvider,
                          trackPath: trackPath,
                        );
                  },
                ),
                ListTile(
                  dense: true,
                  leading: const Icon(Symbols.music_video),
                  title: Text('netease'.tr()),
                  shape: RoundedRectangleBorder(
                    borderRadius: const BorderRadius.all(Radius.circular(12)),
                  ),
                  onTap: () async {
                    Navigator.of(context).pop();
                    await ref
                        .read(lyricsFetcherProvider.notifier)
                        .fetchLyricsForTrack(
                          trackId: track.id,
                          searchTerm: searchTerm,
                          provider: neteaseProvider,
                          trackPath: trackPath,
                        );
                  },
                ),
                ListTile(
                  dense: true,
                  leading: const Icon(Symbols.library_books),
                  title: Text('lrclib'.tr()),
                  shape: RoundedRectangleBorder(
                    borderRadius: const BorderRadius.all(Radius.circular(12)),
                  ),
                  onTap: () async {
                    Navigator.of(context).pop();
                    await ref
                        .read(lyricsFetcherProvider.notifier)
                        .fetchLyricsForTrack(
                          trackId: track.id,
                          searchTerm: searchTerm,
                          provider: lrclibProvider,
                          trackPath: trackPath,
                        );
                  },
                ),
                ListTile(
                  dense: true,
                  leading: const Icon(Symbols.travel_explore),
                  title: Text('pickFromSongList'.tr()),
                  subtitle: Text(
                    ref.read(metadataChannelProvider) == MetadataChannel.qq
                        ? 'channelQq'.tr()
                        : 'channelNetease'.tr(),
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: const BorderRadius.all(Radius.circular(12)),
                  ),
                  onTap: () async {
                    Navigator.of(context).pop();
                    await _pickLyricsFromSongList(context, track);
                  },
                ),
                ListTile(
                  dense: true,
                  leading: const Icon(Symbols.file_upload),
                  title: Text('manualImport'.tr()),
                  shape: RoundedRectangleBorder(
                    borderRadius: const BorderRadius.all(Radius.circular(12)),
                  ),
                  onTap: () async {
                    Navigator.of(context).pop();
                    await _importLyricsForTrack(context, ref, track, trackPath);
                  },
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text('cancel'.tr()),
        ),
      ],
    );
  }

  /// Song-list picker over the configured online channel; applies ONLY the
  /// lyrics of the chosen song.
  Future<void> _pickLyricsFromSongList(
    BuildContext context,
    db.Track track,
  ) async {
    final channel = ref.read(metadataChannelProvider);
    final impl = metadataChannelImpl(
      channel == MetadataChannel.qq ? OnlineChannel.qq : OnlineChannel.netease,
    );

    final match = await showDialog<OnlineMatch>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text('pickFromSongList'.tr()),
          content: SizedBox(
            width: 420,
            height: 320,
            child: FutureBuilder<List<OnlineMatch>>(
              future: impl.search(track.title, artist: track.artist),
              builder: (innerContext, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(),
                        const Gap(12),
                        Text('onlineSearching'.tr()),
                      ],
                    ),
                  );
                }
                final results = snapshot.data ?? const <OnlineMatch>[];
                if (results.isEmpty) {
                  return Center(child: Text('noOnlineResults'.tr()));
                }
                return ListView.builder(
                  itemCount: results.length,
                  itemBuilder: (itemContext, index) {
                    final item = results[index];
                    return ListTile(
                      dense: true,
                      title: Text(item.title),
                      subtitle: Text(
                        '${item.artist}${item.album == null ? '' : ' - ${item.album}'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => Navigator.pop(dialogContext, item),
                    );
                  },
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, null),
              child: Text('cancel'.tr()),
            ),
          ],
        );
      },
    );
    if (match == null || !context.mounted) return;

    final lrc = await impl.fetchLyric(match.songId);
    if (!context.mounted) return;
    if (lrc == null || lrc.trim().isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('noOnlineResults'.tr())));
      return;
    }

    final lyricsData = LyricsParser.parse(lrc, '${match.title}.lrc');
    await ref
        .read(trackRepositoryProvider.notifier)
        .updateLyrics(track.id, lyricsData.toJsonString());
    ref.invalidate(trackByPathProvider(track.path));

    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'importedLyricsLines'.tr(
            args: [match.title, '${lyricsData.lines.length}'],
          ),
        ),
      ),
    );
  }

  Future<void> _importLyricsForTrack(
    BuildContext context,
    WidgetRef ref,
    db.Track track,
    String trackPath,
  ) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['lrc', 'srt', 'txt'],
      allowMultiple: false,
    );

    if (result != null && result.files.isNotEmpty) {
      final file = File(result.files.first.path!);
      final content = await file.readAsString();
      final filename = result.files.first.name;

      final lyricsData = LyricsParser.parse(content, filename);
      final lyricsJson = lyricsData.toJsonString();

      await ref
          .read(trackRepositoryProvider.notifier)
          .updateLyrics(track.id, lyricsJson);

      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Imported ${lyricsData.lines.length} lyrics lines for "${track.title}"',
          ),
        ),
      );
    }
  }
}

class _LyricsAdjustButton extends HookConsumerWidget {
  final Player player;

  const _LyricsAdjustButton({required this.player});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentTrack = ref.watch(currentTrackProvider);

    // For now, skip metadata loading to avoid provider issues
    final AsyncValue<TrackMetadata> metadataAsync = AsyncValue.data(
      TrackMetadata(),
    );
    final musixmatchProviderInstance = ref.watch(musixmatchProvider);
    final neteaseProviderInstance = ref.watch(neteaseProvider);
    final lrclibProviderInstance = ref.watch(lrclibProvider);

    // Don't show the button if there's no current track
    if (currentTrack == null) {
      return const SizedBox.shrink();
    }

    return IconButton(
      icon: const Icon(Symbols.settings_applications),
      iconSize: 24,
      tooltip: 'adjustLyricsTiming'.tr(),
      onPressed: () => _showLyricsRefreshDialog(
        context,
        ref,
        currentTrack,
        metadataAsync,
        musixmatchProviderInstance,
        neteaseProviderInstance,
        lrclibProviderInstance,
      ),
      padding: EdgeInsets.zero,
    );
  }

  void _showFetchLyricsDialog(
    BuildContext context,
    WidgetRef ref,
    db.Track track,
    String trackPath,
    dynamic metadataObj,
    musixmatchProvider,
    neteaseProvider,
    lrclibProvider,
  ) {
    showDialog(
      context: context,
      builder: (context) => _FetchLyricsDialog(
        track: track,
        trackPath: trackPath,
        metadataObj: metadataObj,
        ref: ref,
        musixmatchProvider: musixmatchProvider,
        neteaseProvider: neteaseProvider,
        lrclibProvider: lrclibProvider,
      ),
    );
  }

  void _showLyricsRefreshDialog(
    BuildContext context,
    WidgetRef ref,
    CurrentTrackData currentTrack,
    AsyncValue<TrackMetadata> metadataAsync,
    musixmatchProvider,
    neteaseProvider,
    lrclibProvider,
  ) {
    // Convert CurrentTrackData to db.Track for compatibility
    final track = db.Track(
      id: currentTrack.id,
      title: currentTrack.title,
      artist: currentTrack.artist,
      album: currentTrack.album,
      path: currentTrack.path,
      lyrics: currentTrack.lyrics,
      lyricsOffset: currentTrack.lyricsOffset,
      duration: null,
      artUri: null,
      addedAt: DateTime.now(),
    );

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('lyricsOptions'.tr()),
        content: Column(
          spacing: 8,
          mainAxisSize: MainAxisSize.min,
          children: [
            Column(
              spacing: 8,
              children: [
                Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        icon: const Icon(Symbols.refresh),
                        label: Text('refetch'.tr()),
                        onPressed: () {
                          Navigator.of(context).pop();
                          final metadata = metadataAsync.value;
                          _showFetchLyricsDialog(
                            context,
                            ref,
                            track,
                            currentTrack.path,
                            metadata,
                            musixmatchProvider,
                            neteaseProvider,
                            lrclibProvider,
                          );
                        },
                      ),
                    ),
                    Expanded(
                      child: ElevatedButton.icon(
                        icon: const Icon(Symbols.clear),
                        label: Text('clear'.tr()),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.red,
                          foregroundColor: Colors.white,
                        ),
                        onPressed: () async {
                          Navigator.of(context).pop();
                          debugPrint('Clearing lyrics for track ${track.id}');
                          final database = ref.read(databaseProvider);
                          await (database.update(
                            database.tracks,
                          )..where((t) => t.id.equals(track.id))).write(
                            db.TracksCompanion(
                              lyrics: const drift.Value.absent(),
                            ),
                          );
                          debugPrint('Cleared lyrics from database');

                          // Update current track provider if this is the current track
                          final currentTrackNotifier = ref.read(
                            currentTrackProvider.notifier,
                          );
                          final currentTrackState = ref.watch(
                            currentTrackProvider,
                          );
                          if (currentTrackState != null &&
                              currentTrackState.id == track.id) {
                            final updatedTrack = currentTrackState.copyWith(
                              lyrics: null,
                            );
                            currentTrackNotifier.setTrack(updatedTrack);
                            debugPrint(
                              'Updated current track provider - cleared lyrics',
                            );
                          }

                          // Invalidate the track provider to refresh the UI
                          ref.invalidate(
                            trackByPathProvider(currentTrack.path),
                          );
                          debugPrint(
                            'Invalidated track provider for ${currentTrack.path}',
                          );
                        },
                      ),
                    ),
                  ],
                ),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    icon: const Icon(Symbols.sync),
                    label: Text('liveLyricsSync'.tr()),
                    onPressed: () {
                      Navigator.of(context).pop();
                      _showLiveLyricsSyncDialog(
                        context,
                        ref,
                        track,
                        currentTrack.path,
                        player,
                      );
                    },
                  ),
                ),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    icon: const Icon(Symbols.tune),
                    label: Text('manualOffset'.tr()),
                    onPressed: () {
                      Navigator.of(context).pop();
                      _showLyricsOffsetDialog(
                        context,
                        ref,
                        track,
                        currentTrack.path,
                      );
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text('cancel'.tr()),
          ),
        ],
      ),
    );
  }

  void _showLyricsOffsetDialog(
    BuildContext context,
    WidgetRef ref,
    db.Track track,
    String trackPath,
  ) {
    final offsetController = TextEditingController(
      text: track.lyricsOffset.toString(),
    );

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('adjustLyricsTiming'.tr()),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('enterOffsetMs'.tr()),
            const SizedBox(height: 16),
            TextField(
              controller: offsetController,
              decoration: InputDecoration(labelText: 'offsetMs'.tr()),
              keyboardType: TextInputType.number,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text('cancel'.tr()),
          ),
          TextButton(
            onPressed: () async {
              final offset = int.tryParse(offsetController.text) ?? 0;
              Navigator.of(context).pop();

              final database = ref.read(databaseProvider);
              await (database.update(database.tracks)
                    ..where((t) => t.id.equals(track.id)))
                  .write(db.TracksCompanion(lyricsOffset: drift.Value(offset)));

              // Invalidate the track provider to refresh the UI
              ref.invalidate(trackByPathProvider(trackPath));
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _showLiveLyricsSyncDialog(
    BuildContext context,
    WidgetRef ref,
    db.Track track,
    String trackPath,
    Player player,
  ) {
    showDialog(
      context: context,
      useSafeArea: false,
      builder: (dialogContext) => _LiveLyricsSyncDialog(
        track: track,
        trackPath: trackPath,
        player: player,
      ),
    );
  }
}

class _ViewToggleButton extends StatelessWidget {
  final ValueNotifier<ViewMode> viewMode;

  const _ViewToggleButton({required this.viewMode});

  @override
  Widget build(BuildContext context) {
    IconData getIcon() {
      switch (viewMode.value) {
        case ViewMode.cover:
          return Symbols.album;
        case ViewMode.lyrics:
          return Symbols.lyrics;
        case ViewMode.queue:
          return Symbols.queue_music;
      }
    }

    String getTooltip() {
      switch (viewMode.value) {
        case ViewMode.cover:
          return 'showLyrics'.tr();
        case ViewMode.lyrics:
          return 'showQueue'.tr();
        case ViewMode.queue:
          return 'showCover'.tr();
      }
    }

    return Positioned(
      top:
          MediaQuery.of(context).padding.top +
          16 +
          (isDesktopPlatform() ? 28 : 0),
      right: 16,
      child: IconButton(
        icon: Icon(getIcon()),
        iconSize: 24,
        tooltip: getTooltip(),
        onPressed: () {
          switch (viewMode.value) {
            case ViewMode.cover:
              viewMode.value = ViewMode.lyrics;
              break;
            case ViewMode.lyrics:
              viewMode.value = ViewMode.queue;
              break;
            case ViewMode.queue:
              viewMode.value = ViewMode.cover;
              break;
          }
        },
        padding: EdgeInsets.zero,
      ),
    );
  }
}

class _QueueView extends HookConsumerWidget {
  final Player player;

  const _QueueView({super.key, required this.player});

  /// Shifts every selected position one slot toward [up] while keeping the
  /// relative order inside the selection and inside the rest of the list.
  static List<int> _shiftedOrder(int n, Set<int> selected, bool up) {
    final order = List<int>.generate(n, (i) => i);
    if (up) {
      for (var i = 0; i < order.length; i++) {
        if (selected.contains(order[i]) &&
            i > 0 &&
            !selected.contains(order[i - 1])) {
          final t = order[i];
          order[i] = order[i - 1];
          order[i - 1] = t;
        }
      }
    } else {
      for (var i = order.length - 1; i >= 0; i--) {
        if (selected.contains(order[i]) &&
            i < order.length - 1 &&
            !selected.contains(order[i + 1])) {
          final t = order[i];
          order[i] = order[i + 1];
          order[i + 1] = t;
        }
      }
    }
    return order;
  }

  /// Realizes [desired] (an ordering of original indices) through successive
  /// single-item [Player.move] calls and returns `posOf`, where
  /// `posOf[originalIndex]` is the item's new position.
  Future<List<int>> _applyOrder(Player player, List<int> desired) async {
    final current = List<int>.generate(desired.length, (i) => i);
    for (var slot = 0; slot < desired.length; slot++) {
      final wanted = desired[slot];
      final pos = current.indexOf(wanted);
      if (pos != slot) {
        await player.move(pos, slot);
        current.removeAt(pos);
        current.insert(slot, wanted);
      }
    }
    final posOf = List<int>.generate(desired.length, (i) => i);
    for (var slot = 0; slot < current.length; slot++) {
      posOf[current[slot]] = slot;
    }
    return posOf;
  }

  /// Moves the selected block one slot and remaps the selection to the
  /// items' new positions so the user can keep nudging it around.
  Future<void> _moveBlock(
    Player player,
    Playlist playlist,
    ValueNotifier<Set<int>> selected,
    bool up,
  ) async {
    final sel = selected.value;
    if (sel.isEmpty || playlist.medias.isEmpty) return;
    final posOf = await _applyOrder(
      player,
      _shiftedOrder(playlist.medias.length, sel, up),
    );
    selected.value = {for (final old in sel) posOf[old]};
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isMobile = MediaQuery.sizeOf(context).width <= 800;
    final selected = useState<Set<int>>({});
    final selecting = selected.value.isNotEmpty;

    return Column(
      children: [
        Expanded(
          child: StreamBuilder<Playlist>(
            stream: player.stream.playlist,
            initialData: player.state.playlist,
            builder: (context, snapshot) {
              final playlist = snapshot.data;
              if (playlist == null || playlist.medias.isEmpty) {
                return Center(child: Text('noTracksInQueue'.tr()));
              }

              void toggle(int index) {
                final next = Set<int>.from(selected.value);
                if (!next.remove(index)) next.add(index);
                selected.value = next;
              }

              Widget list = ReorderableListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 32, 16, 16),
                itemCount: playlist.medias.length,
                buildDefaultDragHandles: true,
                onReorderItem: (oldIndex, newIndex) {
                  player.move(oldIndex, newIndex);
                },
                itemBuilder: (context, index) {
                  final media = playlist.medias[index];
                  final isCurrent = index == playlist.index;
                  final trackPath = media.extras?['trackPath'] ?? media.uri;
                  final trackAsync = ref.watch(trackByPathProvider(trackPath));

                  return trackAsync.when(
                    loading: () => SizedBox(
                      key: Key('loading_$index'),
                      height: 72,
                      child: const Center(child: CircularProgressIndicator()),
                    ),
                    error: (error, stack) => Dismissible(
                      key: Key('queue_item_error_$index'),
                      direction: DismissDirection.endToStart,
                      background: Container(
                        color: Colors.red,
                        alignment: Alignment.centerRight,
                        padding: const EdgeInsets.only(right: 20),
                        child: const Icon(Symbols.delete, color: Colors.white),
                      ),
                      onDismissed: (direction) => player.remove(index),
                      child: TrackTile(
                        leading: Text(
                          (index + 1).toString().padLeft(2, '0'),
                          style: TextStyle(fontSize: 14),
                        ).padding(right: 8),
                        track: db.Track(
                          id: -1,
                          path: trackPath,
                          title: Uri.parse(media.uri).pathSegments.last,
                          artist:
                              media.extras?['artist'] as String? ??
                              'Unknown Artist',
                          album: media.extras?['album'] as String?,
                          duration: null,
                          artUri: null,
                          lyrics: null,
                          lyricsOffset: 0,
                          addedAt: DateTime.now(),
                        ),
                        isPlaying: isCurrent,
                        onTap: () => player.jump(index),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                      ),
                    ),
                    data: (track) =>
                        ReorderableDelayedDragStartListener(
                          index: index,
                          child: Dismissible(
                            key: Key('queue_item_$index'),
                            direction: selecting
                                ? DismissDirection.none
                                : DismissDirection.endToStart,
                            background: Container(
                              color: Colors.red,
                              alignment: Alignment.centerRight,
                              padding: const EdgeInsets.only(right: 20),
                              child: const Icon(
                                Symbols.delete,
                                color: Colors.white,
                              ),
                            ),
                            onDismissed: (direction) => player.remove(index),
                            child: TrackTile(
                              leading: selecting
                                  ? Checkbox(
                                      value: selected.value.contains(index),
                                      onChanged: (_) => toggle(index),
                                    )
                                  : Text(
                                      (index + 1).toString().padLeft(2, '0'),
                                      style: TextStyle(fontSize: 14),
                                    ).padding(right: 8),
                              track:
                                  track ??
                                  db.Track(
                                    id: -1,
                                    path: trackPath,
                                    title: Uri.parse(
                                      media.uri,
                                    ).pathSegments.last,
                                    artist:
                                        media.extras?['artist'] as String? ??
                                        'Unknown Artist',
                                    album: media.extras?['album'] as String?,
                                    duration: null,
                                    artUri: null,
                                    lyrics: null,
                                    lyricsOffset: 0,
                                    addedAt: DateTime.now(),
                                  ),
                              isPlaying: isCurrent && !selecting,
                              onTap: () {
                                if (selecting) {
                                  toggle(index);
                                } else {
                                  player.jump(index);
                                }
                              },
                              onLongPress: () => toggle(index),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                            ),
                          ),
                        ).clipRRect(
                          all: 8,
                          key: Key('queue_item_error_${index}_rect'),
                        ),
                  );
                },
              );

              if (!selecting) return list;
              return Column(
                children: [
                  Material(
                    color: Theme.of(
                      context,
                    ).colorScheme.surfaceContainerHighest,
                    child: Row(
                      children: [
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(left: 16),
                            child: Text(
                              'selected'.tr(
                                args: [selected.value.length.toString()],
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Symbols.arrow_upward),
                          tooltip: 'up'.tr(),
                          onPressed: () =>
                              _moveBlock(player, playlist, selected, true),
                        ),
                        IconButton(
                          icon: const Icon(Symbols.arrow_downward),
                          tooltip: 'down'.tr(),
                          onPressed: () =>
                              _moveBlock(player, playlist, selected, false),
                        ),
                        IconButton(
                          icon: const Icon(Symbols.check),
                          tooltip: 'done'.tr(),
                          onPressed: () => selected.value = {},
                        ),
                        const Gap(4),
                      ],
                    ),
                  ),
                  Expanded(child: list),
                ],
              );
            },
          ),
        ),
        if (isMobile) MiniPlayer(enableTapToOpen: false),
      ],
    );
  }
}

class _FanLyricsView extends HookConsumerWidget {
  final LyricsData lyrics;
  final Player player;
  final db.Track track;

  const _FanLyricsView({
    super.key,
    required this.lyrics,
    required this.player,
    required this.track,
  });

  static const int _half = 5;
  static const double _itemExtent = 48;
  static const Duration _animDuration = Duration(milliseconds: 400);
  static const Curve _animCurve = Curves.easeOutCubic;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Fractional viewport center, in line units. Keeping it continuous
    // makes manual dragging glide smoothly instead of jumping per line.
    final centerFraction = useState(0.0);
    final userScrolling = useState(false);
    // After the user finishes browsing, auto-tracking resumes only once
    // playback — while actually playing — reaches a NEW line at least
    // one second after release.
    final releasedAt = useRef<DateTime?>(null);
    final releasedOnIndex = useRef(-1);
    final seenPlayingIndex = useRef(0);

    // High-frequency karaoke progress lives in a notifier so position ticks
    // repaint ONLY the active line's fill instead of the whole fan.
    final progressN = useValueNotifier(0.0);
    // Current line index drives layout; it changes far less often than ticks.
    final currentIndexN = useState(0);

    void beginManualScroll() {
      releasedAt.value = null;
      userScrolling.value = true;
    }

    void markReleased() {
      releasedAt.value = DateTime.now();
      releasedOnIndex.value = seenPlayingIndex.value;
    }

    void step(int direction) {
      beginManualScroll();
      var target = centerFraction.value.round() + direction;
      if (target < 0) target = 0;
      if (target >= lyrics.lines.length) target = lyrics.lines.length - 1;
      if (target != centerFraction.value.round()) {
        centerFraction.value = target.toDouble();
      }
      markReleased();
    }

    useEffect(() {
      void applyPosition(Duration pos) {
        final positionMs = pos.inMilliseconds + track.lyricsOffset;
        final total = lyrics.lines.length;
        if (total == 0) return;

        int index = 0;
        for (int i = 0; i < total; i++) {
          if ((lyrics.lines[i].timeMs ?? 0) <= positionMs) {
            index = i;
          } else {
            break;
          }
        }

        // Progress within the active line (karaoke fill).
        final activeStart = lyrics.lines[index].timeMs ?? 0;
        final activeEnd = index < total - 1
            ? (lyrics.lines[index + 1].timeMs ?? activeStart)
            : player.state.duration.inMilliseconds;
        double p = 0.0;
        if (activeEnd > activeStart) {
          p = ((positionMs - activeStart) / (activeEnd - activeStart)).clamp(
            0.0,
            1.0,
          );
        }
        progressN.value = p;

        if (index == currentIndexN.value) return;

        // Detect playback advancing to a new line while the user is
        // browsing: hand control back only if it is still playing and the
        // arrival happened more than a second after release. While paused,
        // or before that, the view stays wherever the user left it.
        final wasSeen = seenPlayingIndex.value;
        seenPlayingIndex.value = index;
        if (userScrolling.value &&
            wasSeen >= 0 &&
            index != wasSeen &&
            player.state.playing &&
            releasedAt.value != null &&
            DateTime.now().difference(releasedAt.value!).inMilliseconds >
                1000) {
          releasedAt.value = null;
          userScrolling.value = false;
          centerFraction.value = index.toDouble();
        }

        currentIndexN.value = index;
        if (!userScrolling.value) {
          centerFraction.value = index.toDouble();
        }
      }

      // Seed the current index immediately (e.g. after opening the screen).
      applyPosition(player.state.position);
      final sub = player.stream.position.listen(applyPosition);
      return sub.cancel;
    }, [player, lyrics, track.lyricsOffset]);

    final total = lyrics.lines.length;
    if (total == 0) {
      return const SizedBox.shrink();
    }
    final currentIndex = currentIndexN.value.clamp(0, total - 1);
    final viewCenter = centerFraction.value;

    // Render one extra faded ring beyond the visible window so rows
    // slide in/out smoothly while scrolling.
    final firstVisible = math.max(0, viewCenter.floor() - _half - 1);
    final lastVisible = math.min(total - 1, viewCenter.ceil() + _half + 1);

    return LayoutBuilder(
      builder: (context, constraints) {
        final paneW = constraints.maxWidth;
        final paneH = constraints.maxHeight;

        // Virtual circle: its center sits to the left of the pane.
        // Every visible line's center lies on the same radius, and each
        // line is rotated by its own angular position so all lines stay
        // tangent to the circle, forming a true fan/arc.
        final lineWidth = math.max(
          math.min(paneW * 0.68, 640.0),
          math.min(paneW - 16.0, 220.0),
        );
        // Fan arc around a virtual pivot left of the pane: the current
        // line's center anchors near 55% width, every other line keeps
        // the same radius and rotates tangentially.
        final pivot = Offset(-paneW * 0.20, paneH / 2);
        final radius = math.max(paneW * 0.55 - pivot.dx, 420.0);
        var anchorX = paneW * 0.55;
        anchorX = anchorX.clamp(
          lineWidth / 2 + 8,
          math.max(lineWidth / 2 + 8, paneW - lineWidth / 2 - 8),
        );

        final theme = Theme.of(context);
        final primaryColor = theme.colorScheme.primary;

        Widget buildLine(int i) {
          final line = lyrics.lines[i];
          // Fractional distance from the viewport center keeps position,
          // rotation and opacity continuous during manual scrolling.
          final signedDist = i - viewCenter;
          final dist = signedDist.abs();
          final isActiveLine = i == currentIndex;
          final t = (dist / _half).clamp(0.0, 1.4);

          double opacity;
          if (dist > _half + 1) {
            // Extra ring outside the visible window: fully transparent
            // so entering/exiting rows fade instead of popping.
            opacity = 0.0;
          } else if (dist > _half) {
            opacity = 0.25 * (_half + 1 - dist);
          } else {
            opacity = math.max(0.25, 1.0 - t * 0.6);
          }
          final textAlpha = math.max(0.4, 0.85 - t * 0.45);
          final dimColor = theme.colorScheme.onSurface.withValues(
            alpha: textAlpha,
          );

          Widget lineChild = Text(
            line.text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          );

          if (isActiveLine) {
            // Only this tiny subtree rebuilds on every position tick.
            lineChild = ValueListenableBuilder<double>(
              valueListenable: progressN,
              builder: (context, progress, child) {
                if (progress <= 0.0 || progress >= 1.0) return child!;
                return ShaderMask(
                  shaderCallback: (bounds) => LinearGradient(
                    colors: [primaryColor, dimColor],
                    stops: [progress, progress],
                  ).createShader(bounds),
                  child: child!,
                );
              },
              child: lineChild,
            );
          }

          return Align(
            alignment: Alignment.topLeft,
            child: AnimatedOpacity(
              opacity: opacity,
              duration: _animDuration,
              curve: _animCurve,
              child: TweenAnimationBuilder<double>(
                tween: Tween(
                  end: math.asin(
                    (signedDist * _itemExtent / radius).clamp(-1.0, 1.0),
                  ),
                ),
                duration: _animDuration,
                curve: _animCurve,
                builder: (context, theta, child) {
                  // Center of this line on the shared circle; rotating
                  // the line by theta about its own center equals
                  // rotating it rigidly about the virtual pivot.
                  final center = Offset(
                    pivot.dx + radius * math.cos(theta),
                    pivot.dy + radius * math.sin(theta),
                  );
                  return Transform.translate(
                    offset: Offset(
                      center.dx - lineWidth / 2,
                      center.dy - _itemExtent / 2,
                    ),
                    child: Transform.rotate(
                      angle: theta,
                      alignment: Alignment.center,
                      child: child,
                    ),
                  );
                },
                child: InkWell(
                  onTap: () {
                    if (line.timeMs != null) {
                      player.seek(Duration(milliseconds: line.timeMs!));
                    }
                  },
                  child: SizedBox(
                    width: lineWidth,
                    height: _itemExtent,
                    child: Center(
                      child: AnimatedDefaultTextStyle(
                        duration: _animDuration,
                        curve: _animCurve,
                        style: theme.textTheme.bodyLarge!.copyWith(
                          fontSize: isActiveLine ? 19 : 16,
                          fontWeight: isActiveLine
                              ? FontWeight.bold
                              : FontWeight.normal,
                          color: isActiveLine ? primaryColor : dimColor,
                        ),
                        child: lineChild,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        final visibleLines = <Widget>[
          const Positioned.fill(child: ColoredBox(color: Colors.transparent)),
          for (int i = firstVisible; i <= lastVisible; i++)
            KeyedSubtree(key: ValueKey('fan-line-$i'), child: buildLine(i)),
        ];

        return GestureDetector(
          onVerticalDragStart: (_) => beginManualScroll(),
          onVerticalDragUpdate: (details) {
            var next = centerFraction.value - details.delta.dy / _itemExtent;
            if (next < 0) next = 0;
            if (next >= lyrics.lines.length) {
              next = lyrics.lines.length - 1.0;
            }
            centerFraction.value = next;
          },
          onVerticalDragEnd: (_) {
            // Snap to the nearest whole line; auto-tracking resumes
            // later per the release rules above.
            var snapped = centerFraction.value.round();
            if (snapped < 0) snapped = 0;
            if (snapped >= lyrics.lines.length) {
              snapped = lyrics.lines.length - 1;
            }
            centerFraction.value = snapped.toDouble();
            markReleased();
          },
          child: Listener(
            onPointerSignal: (event) {
              if (event is PointerScrollEvent) {
                if (event.scrollDelta.dy > 10) {
                  step(1);
                } else if (event.scrollDelta.dy < -10) {
                  step(-1);
                }
              }
            },
            child: ClipRect(child: Stack(children: visibleLines)),
          ),
        );
      },
    );
  }
}

class TimedLyricsView extends ConsumerWidget {
  final LyricsData lyrics;
  final Player player;
  final db.Track track;

  const TimedLyricsView({
    super.key,
    required this.lyrics,
    required this.player,
    required this.track,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Get lyrics mode setting
    final lyricsMode = ref.watch(lyricsModeProvider);
    final isDesktop = MediaQuery.sizeOf(context).width > 800;

    // Determine if we should use curved (desktop-style) or flat (mobile-style) lyrics
    final useCurvedStyle = switch (lyricsMode) {
      LyricsMode.curved => true,
      LyricsMode.flat => false,
      LyricsMode.auto =>
        isDesktop, // Auto mode: curved on desktop, flat on mobile
    };

    if (lyrics.lines.isEmpty) return const SizedBox.shrink();
    final key = ValueKey((track.id, lyrics));
    if (useCurvedStyle) {
      return _FanLyricsView(
        key: key,
        lyrics: lyrics,
        player: player,
        track: track,
      );
    }
    return _FlatLyricsView(
      key: key,
      lyrics: lyrics,
      player: player,
      track: track,
    );
  }
}

class _FlatLyricsView extends HookWidget {
  const _FlatLyricsView({
    super.key,
    required this.lyrics,
    required this.player,
    required this.track,
  });

  final LyricsData lyrics;
  final Player player;
  final db.Track track;

  @override
  Widget build(BuildContext context) {
    final listController = useMemoized(() => ListController(), []);
    final scrollController = useScrollController();

    // Use track directly to access lyrics offset
    final lyricsOffset = track.lyricsOffset;

    // Position ticks land in a listener and only touch notifiers; the view
    // itself rebuilds solely when the active line changes.
    final currentIndexN = useState(0);
    final progressN = useValueNotifier(0.0);

    useEffect(() {
      void applyPosition(Duration pos) {
        final positionMs = pos.inMilliseconds + lyricsOffset;
        final total = lyrics.lines.length;
        if (total == 0) return;

        int index = 0;
        for (int i = 0; i < total; i++) {
          if ((lyrics.lines[i].timeMs ?? 0) <= positionMs) {
            index = i;
          } else {
            break;
          }
        }

        // Karaoke progress within the active line.
        final activeStart = lyrics.lines[index].timeMs ?? 0;
        final activeEnd = index < total - 1
            ? (lyrics.lines[index + 1].timeMs ?? activeStart)
            : player.state.duration.inMilliseconds;
        double p = 0.0;
        if (activeEnd > activeStart) {
          p = ((positionMs - activeStart) / (activeEnd - activeStart)).clamp(
            0.0,
            1.0,
          );
        }
        progressN.value = p;

        if (index != currentIndexN.value) {
          currentIndexN.value = index;
        }
      }

      applyPosition(player.state.position);
      final sub = player.stream.position.listen(applyPosition);
      return sub.cancel;
    }, [player, lyrics, lyricsOffset]);
    final currentIndex = currentIndexN.value;
    useEffect(() {
      var cancelled = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (cancelled ||
            !context.mounted ||
            !listController.isAttached ||
            !scrollController.hasClients ||
            !scrollController.position.hasContentDimensions) {
          return;
        }
        listController.animateToItem(
          index: currentIndex,
          scrollController: scrollController,
          alignment: 0.5,
          duration: (_) => const Duration(milliseconds: 300),
          curve: (_) => Curves.easeOutCubic,
        );
      });
      return () => cancelled = true;
    }, [currentIndex]);

    return ValueListenableBuilder<double>(
      valueListenable: progressN,
      builder: (context, progress, _) {
        return SuperListView.builder(
          padding: EdgeInsets.only(
            top: 0.25 * MediaQuery.sizeOf(context).height,
            bottom: 0.25 * MediaQuery.sizeOf(context).height,
          ),
          listController: listController,
          controller: scrollController,
          itemCount: lyrics.lines.length,
          itemBuilder: (context, index) {
            final line = lyrics.lines[index];
            final isActive = index == currentIndex;

            return InkWell(
              onTap: () {
                if (line.timeMs != null) {
                  player.seek(Duration(milliseconds: line.timeMs!));
                }
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 8,
                  horizontal: 16,
                ),
                child: AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 200),
                  style: Theme.of(context).textTheme.bodyLarge!.copyWith(
                    fontSize: isActive ? 20 : 16,
                    fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
                    color: isActive
                        ? Theme.of(context).colorScheme.primary
                        : Theme.of(
                            context,
                          ).colorScheme.onSurface.withValues(alpha: 0.7),
                  ),
                  textAlign: TextAlign.center,
                  child: () {
                    final displayText = line.text;

                    return isActive && progress > 0.0 && progress < 1.0
                        ? ShaderMask(
                            shaderCallback: (bounds) => LinearGradient(
                              colors: [
                                Theme.of(context).colorScheme.primary,
                                Theme.of(
                                  context,
                                ).colorScheme.onSurface.withValues(alpha: 0.7),
                              ],
                              stops: [progress, progress],
                            ).createShader(bounds),
                            child: Text(displayText),
                          )
                        : Text(displayText);
                  }(),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _PlayerControls extends HookWidget {
  final Player player;
  final TrackMetadata? currentMetadata;
  final Media media;
  final String trackPath;

  const _PlayerControls({
    required this.player,
    required this.currentMetadata,
    required this.media,
    required this.trackPath,
  });

  @override
  Widget build(BuildContext context) {
    final isDragging = useState(false);
    final dragValue = useState(0.0);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Title & Artist
        Column(
          children: [
            Text(
              currentMetadata?.title ?? Uri.parse(media.uri).pathSegments.last,
              style: Theme.of(context).textTheme.headlineSmall,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 8),
            Text(
              currentMetadata?.artist ?? 'Unknown Artist',
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
          ],
        ),

        const SizedBox(height: 24),

        // Progress Bar
        StreamBuilder<Duration>(
          stream: player.stream.position,
          initialData: player.state.position,
          builder: (context, snapshot) {
            final position = snapshot.data ?? Duration.zero;

            return StreamBuilder<Duration>(
              stream: player.stream.duration,
              initialData: player.state.duration,
              builder: (context, durationSnapshot) {
                final totalDuration = durationSnapshot.data ?? Duration.zero;
                final max = totalDuration.inMilliseconds.toDouble();
                final positionValue = position.inMilliseconds.toDouble().clamp(
                  0.0,
                  max > 0 ? max : 0.0,
                );

                final currentValue = isDragging.value
                    ? dragValue.value
                    : positionValue;

                return Column(
                  children: [
                    Slider(
                      value: currentValue,
                      min: 0,
                      max: max > 0 ? max : 1.0,
                      onChanged: (val) {
                        isDragging.value = true;
                        dragValue.value = val;
                      },
                      onChangeEnd: (val) {
                        isDragging.value = false;
                        player.seek(Duration(milliseconds: val.toInt()));
                      },
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24.0),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            formatDuration(
                              Duration(milliseconds: currentValue.toInt()),
                            ),
                          ),
                          Text(formatDuration(totalDuration)),
                        ],
                      ),
                    ),
                  ],
                );
              },
            );
          },
        ),

        const SizedBox(height: 16),

        // Media Controls
        Row(
          spacing: 8,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // Previous
            IconButton(
              icon: const Icon(Symbols.skip_previous, size: 32),
              onPressed: player.previous,
            ),
            // Play/Pause
            StreamBuilder<bool>(
              stream: player.stream.playing,
              initialData: player.state.playing,
              builder: (context, snapshot) {
                final playing = snapshot.data ?? false;
                return IconButton.filled(
                  icon: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 100),
                    transitionBuilder:
                        (Widget child, Animation<double> animation) {
                          return ScaleTransition(
                            scale: animation,
                            child: child,
                          );
                        },
                    child: Icon(
                      playing
                          ? Symbols.pause_rounded
                          : Symbols.play_arrow_rounded,
                      fill: 1,
                      key: ValueKey<bool>(playing),
                      size: 48,
                    ),
                  ),
                  onPressed: playing ? player.pause : player.play,
                  iconSize: 48,
                );
              },
            ),
            // Next
            IconButton(
              icon: const Icon(Symbols.skip_next, size: 32),
              onPressed: player.next,
            ),
            // Unified playback mode selector.
            _PlayModeButton(player: player),
          ],
        ),
        const SizedBox(height: 16),
        // Volume Slider
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24.0),
          child: Row(
            spacing: 16,
            children: [
              _LyricsAdjustButton(player: player),
              Expanded(
                child: StreamBuilder<double>(
                  stream: player.stream.volume,
                  initialData: player.state.volume,
                  builder: (context, snapshot) {
                    final volume = snapshot.data ?? 100.0;
                    return Row(
                      children: [
                        Icon(
                          volume == 0
                              ? Symbols.volume_off
                              : volume < 50
                              ? Symbols.volume_down
                              : Symbols.volume_up,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                        Expanded(
                          child: Slider(
                            value: volume,
                            min: 0,
                            max: 100,
                            divisions: 100,
                            label: volume.round().toString(),
                            onChanged: (value) {
                              player.setVolume(value);
                            },
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  String formatDuration(Duration d) {
    final minutes = d.inMinutes;
    final seconds = d.inSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }
}

// Provider to fetch a single track by path
final trackByPathProvider = FutureProvider.family<db.Track?, String>((
  ref,
  trackPath,
) async {
  final database = ref.watch(databaseProvider);
  return (database.select(
    database.tracks,
  )..where((t) => t.path.equals(trackPath))).getSingleOrNull();
});

// Dialog for live lyrics synchronization
class _LiveLyricsSyncDialog extends HookConsumerWidget {
  final db.Track track;
  final String trackPath;
  final Player player;

  const _LiveLyricsSyncDialog({
    required this.track,
    required this.trackPath,
    required this.player,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tempOffset = useState(track.lyricsOffset);

    return Scaffold(
      appBar: AppBar(
        title: Text('liveLyricsSync'.tr()),
        leading: IconButton(
          icon: const Icon(Symbols.close),
          onPressed: () => Navigator.of(context).pop(),
        ),
        actions: [
          IconButton(
            icon: const Icon(Symbols.check),
            onPressed: () async {
              // Store context before async operation
              final navigator = Navigator.of(context);

              // Save the adjusted offset
              final database = ref.read(databaseProvider);
              await (database.update(
                database.tracks,
              )..where((t) => t.id.equals(track.id))).write(
                db.TracksCompanion(lyricsOffset: drift.Value(tempOffset.value)),
              );

              // Update current track provider if this is the current track
              final currentTrackNotifier = ref.read(
                currentTrackProvider.notifier,
              );
              final currentTrack = ref.watch(currentTrackProvider);
              if (currentTrack != null && currentTrack.id == track.id) {
                final updatedTrack = currentTrack.copyWith(
                  lyricsOffset: tempOffset.value,
                );
                currentTrackNotifier.setTrack(updatedTrack);
                debugPrint(
                  'Updated current track provider with new lyrics offset',
                );
              }

              // Invalidate the track provider to refresh the UI
              ref.invalidate(trackByPathProvider(trackPath));

              navigator.pop();
            },
            tooltip: 'Save',
          ),
          const Gap(8),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: math.max(480, MediaQuery.sizeOf(context).width * 0.4),
          ),
          child: Column(
            children: [
              // Current offset display
              Padding(
                padding: const EdgeInsets.all(16.0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text('offset'.tr(args: [tempOffset.value.toString()])),
                  ],
                ),
              ),

              // Offset adjustment buttons
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16.0),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  runAlignment: WrapAlignment.center,
                  children: [
                    ElevatedButton.icon(
                      icon: const Icon(Symbols.fast_rewind),
                      label: Text('minus100ms'.tr()),
                      onPressed: () =>
                          tempOffset.value = (tempOffset.value - 100),
                    ),
                    ElevatedButton.icon(
                      icon: const Icon(Symbols.skip_previous),
                      label: Text('plus10ms'.tr()),
                      onPressed: () =>
                          tempOffset.value = (tempOffset.value - 10),
                    ),
                    ElevatedButton.icon(
                      icon: const Icon(Symbols.refresh),
                      label: Text('reset'.tr()),
                      onPressed: () => tempOffset.value = 0,
                    ),
                    ElevatedButton.icon(
                      icon: const Icon(Symbols.skip_next),
                      label: Text('plus10ms'.tr()),
                      onPressed: () =>
                          tempOffset.value = (tempOffset.value + 10),
                    ),
                    ElevatedButton.icon(
                      icon: const Icon(Symbols.fast_forward),
                      label: Text('plus100ms'.tr()),
                      onPressed: () =>
                          tempOffset.value = (tempOffset.value + 100),
                    ),
                  ],
                ),
              ),

              // Fine adjustment slider
              Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  children: [
                    Text('fineAdjustment'.tr()),
                    Slider(
                      value: tempOffset.value.toDouble().clamp(-5000.0, 5000.0),
                      min: -5000,
                      max: 5000,
                      divisions: 100,
                      label: '${tempOffset.value}ms',
                      onChanged: (value) => tempOffset.value = value.toInt(),
                    ),
                  ],
                ),
              ),

              // Player controls
              Padding(
                padding: const EdgeInsets.all(16.0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      icon: const Icon(Symbols.skip_previous, size: 32),
                      onPressed: player.previous,
                    ),
                    const SizedBox(width: 16),
                    StreamBuilder<bool>(
                      stream: player.stream.playing,
                      initialData: player.state.playing,
                      builder: (context, snapshot) {
                        final playing = snapshot.data ?? false;
                        return IconButton.filled(
                          icon: Icon(
                            playing ? Symbols.pause : Symbols.play_arrow,
                            size: 48,
                          ),
                          onPressed: playing ? player.pause : player.play,
                          iconSize: 48,
                        );
                      },
                    ),
                    const SizedBox(width: 16),
                    IconButton(
                      icon: const Icon(Symbols.skip_next, size: 32),
                      onPressed: player.next,
                    ),
                  ],
                ),
              ),

              // Progress bar
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16.0),
                child: StreamBuilder<Duration>(
                  stream: player.stream.position,
                  initialData: player.state.position,
                  builder: (context, snapshot) {
                    final position = snapshot.data ?? Duration.zero;
                    return StreamBuilder<Duration>(
                      stream: player.stream.duration,
                      initialData: player.state.duration,
                      builder: (context, durationSnapshot) {
                        final totalDuration =
                            durationSnapshot.data ?? Duration.zero;
                        final max = totalDuration.inMilliseconds.toDouble();
                        final positionValue = position.inMilliseconds
                            .toDouble()
                            .clamp(0.0, max > 0 ? max : 0.0);

                        return Column(
                          children: [
                            Slider(
                              value: positionValue,
                              min: 0,
                              max: max > 0 ? max : 1.0,
                              onChanged: (val) => player.seek(
                                Duration(milliseconds: val.toInt()),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 24.0,
                              ),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    _formatDuration(
                                      Duration(
                                        milliseconds: positionValue.toInt(),
                                      ),
                                    ),
                                  ),
                                  Text(_formatDuration(totalDuration)),
                                ],
                              ),
                            ),
                          ],
                        );
                      },
                    );
                  },
                ),
              ),

              // Lyrics preview with live offset
              Expanded(
                child: _LiveLyricsPreview(
                  track: track,
                  player: player,
                  tempOffset: tempOffset.value,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatDuration(Duration d) {
    final minutes = d.inMinutes;
    final seconds = d.inSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }
}

// Widget for live lyrics preview with temporary offset
class _LiveLyricsPreview extends HookConsumerWidget {
  final db.Track track;
  final Player player;
  final int tempOffset;

  const _LiveLyricsPreview({
    required this.track,
    required this.player,
    required this.tempOffset,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    try {
      final lyricsData = LyricsData.fromJsonString(track.lyrics!);

      if (lyricsData.type != 'timed') {
        return Center(child: Text('onlyTimedLyricsCanBeSynced'.tr()));
      }

      return StreamBuilder<Duration>(
        stream: player.stream.position,
        initialData: player.state.position,
        builder: (context, snapshot) {
          final position = snapshot.data ?? Duration.zero;
          final positionMs = position.inMilliseconds + tempOffset;

          // Find current line index
          int currentIndex = 0;
          for (int i = 0; i < lyricsData.lines.length; i++) {
            if ((lyricsData.lines[i].timeMs ?? 0) <= positionMs) {
              currentIndex = i;
            } else {
              break;
            }
          }

          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: lyricsData.lines.length,
            itemBuilder: (context, index) {
              final line = lyricsData.lines[index];
              final isActive = index == currentIndex;

              // Calculate progress within the current line for fill effect
              double progress = 0.0;
              if (isActive) {
                final startTime = line.timeMs ?? 0;
                final endTime = index < lyricsData.lines.length - 1
                    ? (lyricsData.lines[index + 1].timeMs ?? startTime)
                    : player.state.duration.inMilliseconds;
                if (endTime > startTime) {
                  progress = ((positionMs - startTime) / (endTime - startTime))
                      .clamp(0.0, 1.0);
                }
              }

              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 200),
                  style: Theme.of(context).textTheme.bodyLarge!.copyWith(
                    fontSize: isActive ? 18 : 16,
                    fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
                    color: isActive
                        ? Theme.of(context).colorScheme.primary
                        : Theme.of(
                            context,
                          ).colorScheme.onSurface.withValues(alpha: 0.7),
                  ),
                  textAlign: TextAlign.center,
                  child: () {
                    final displayText = kDebugMode
                        ? '[${_formatTimestamp(line.timeMs ?? 0)}] ${line.text}'
                        : line.text;

                    return isActive && progress > 0.0 && progress < 1.0
                        ? ShaderMask(
                            shaderCallback: (bounds) => LinearGradient(
                              colors: [
                                Theme.of(context).colorScheme.primary,
                                Theme.of(
                                  context,
                                ).colorScheme.onSurface.withValues(alpha: 0.7),
                              ],
                              stops: [progress, progress],
                            ).createShader(bounds),
                            child: Text(displayText),
                          )
                        : Text(displayText);
                  }(),
                ),
              );
            },
          );
        },
      );
    } catch (e) {
      return Center(child: Text('errorLoadingLyrics'.tr(args: [e.toString()])));
    }
  }
}

// Helper function to format milliseconds as timestamp
String _formatTimestamp(int milliseconds) {
  final duration = Duration(milliseconds: milliseconds);
  final minutes = duration.inMinutes;
  final seconds = duration.inSeconds % 60;
  final millisecondsPart =
      (duration.inMilliseconds % 1000) ~/ 10; // Show centiseconds
  return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}.${millisecondsPart.toString().padLeft(2, '0')}';
}

/// Playback modes offered by [_PlayModeButton].
enum _PlayMode {
  sequential,
  shuffle,
  loopAll,
  loopOne;

  String get labelKey => switch (this) {
    _PlayMode.sequential => 'playModeSequential',
    _PlayMode.shuffle => 'playModeShuffle',
    _PlayMode.loopAll => 'playModeLoopAll',
    _PlayMode.loopOne => 'playModeLoopOne',
  };

  IconData get icon => switch (this) {
    _PlayMode.sequential => Symbols.trending_flat,
    _PlayMode.shuffle => Symbols.shuffle,
    _PlayMode.loopAll => Symbols.repeat,
    _PlayMode.loopOne => Symbols.repeat_one,
  };

  bool matches({required bool shuffle, required PlaylistMode mode}) =>
      switch (this) {
        _PlayMode.sequential => !shuffle && mode == PlaylistMode.none,
        _PlayMode.shuffle => shuffle,
        _PlayMode.loopAll => !shuffle && mode == PlaylistMode.loop,
        _PlayMode.loopOne => !shuffle && mode == PlaylistMode.single,
      };

  void apply(Player player) {
    player.setShuffle(this == _PlayMode.shuffle);
    player.setPlaylistMode(switch (this) {
      _PlayMode.sequential => PlaylistMode.none,
      _PlayMode.shuffle => PlaylistMode.none,
      _PlayMode.loopAll => PlaylistMode.loop,
      _PlayMode.loopOne => PlaylistMode.single,
    });
  }
}

/// Single button that shows and switches the current playback mode
/// (sequential / shuffle / repeat all / repeat one).
class _PlayModeButton extends StatelessWidget {
  final Player player;

  const _PlayModeButton({required this.player});

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<_PlayMode>(
      tooltip: 'playMode'.tr(),
      onSelected: (mode) => mode.apply(player),
      itemBuilder: (context) => _PlayMode.values.map((mode) {
        return PopupMenuItem<_PlayMode>(
          value: mode,
          child: Row(
            children: [
              Icon(mode.icon, size: 18),
              const SizedBox(width: 10),
              Text(mode.labelKey.tr()),
            ],
          ),
        );
      }).toList(),
      child: Padding(
        padding: const EdgeInsets.all(8.0),
        child: StreamBuilder<PlaylistMode>(
          stream: player.stream.playlistMode,
          initialData: player.state.playlistMode,
          builder: (context, modeSnapshot) {
            final mode = modeSnapshot.data ?? PlaylistMode.none;
            return StreamBuilder<bool>(
              stream: player.stream.shuffle,
              initialData: player.state.shuffle,
              builder: (context, shuffleSnapshot) {
                final shuffle = shuffleSnapshot.data ?? false;
                final active = _PlayMode.values.firstWhere(
                  (m) => m.matches(shuffle: shuffle, mode: mode),
                  orElse: () => _PlayMode.sequential,
                );
                return Tooltip(
                  message: active.labelKey.tr(),
                  child: Icon(
                    active.icon,
                    color: active == _PlayMode.sequential
                        ? Theme.of(context).disabledColor
                        : Theme.of(context).colorScheme.primary,
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
