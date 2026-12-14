import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:voidmelody/logic/audio_handler.dart';
import 'package:voidmelody/data/track_repository.dart';
import 'package:voidmelody/logic/mpv_hot_restart_cleaner.dart';
import 'package:voidmelody/logic/tray_helpers.dart';
import 'package:voidmelody/logic/window_helpers.dart';
import 'package:voidmelody/providers/audio_provider.dart';
import 'package:voidmelody/providers/cloud_sync_provider.dart';
import 'package:voidmelody/providers/equalizer_provider.dart';
import 'package:voidmelody/providers/theme_provider.dart';
import 'package:voidmelody/router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:audio_service/audio_service.dart' as audio_service;

late AudioHandler _audioHandler;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Dispose mpv handles left over from a previous hot restart BEFORE
  // media_kit initializes, to avoid "Callback invoked after it has been
  // deleted" crashes in debug mode.
  MpvHotRestartCleaner.clean();
  MediaKit.ensureInitialized();

  // Initialize EasyLocalization
  await EasyLocalization.ensureInitialized();

  // Initialize window manager for desktop platforms
  if (isDesktopPlatform()) {
    await initializeWindowManager();
  }

  // Initialize AudioService
  _audioHandler = await audio_service.AudioService.init(
    builder: () => AudioHandler(),
    config: const audio_service.AudioServiceConfig(
      androidNotificationChannelId: 'io.qzz.luolingy.voidmelody.channel.audio',
      androidNotificationChannelName: 'Voidmelody Audio',
      androidNotificationOngoing: true,
    ),
  );

  // Set the audio handler for the provider
  setAudioHandler(_audioHandler);

  runApp(
    EasyLocalization(
      supportedLocales: const [Locale('en'), Locale('zh')],
      path: 'assets/locales',
      fallbackLocale: const Locale('en'),
      child: ProviderScope(
        child: Builder(
          builder: (context) {
            // Get the provider container and set it on the audio handler
            final container = ProviderScope.containerOf(context);
            _audioHandler.setProviderContainer(container);
            return VoidmelodyApp();
          },
        ),
      ),
    ),
  );
}

class VoidmelodyApp extends ConsumerStatefulWidget {
  const VoidmelodyApp({super.key});

  @override
  ConsumerState<VoidmelodyApp> createState() => _VoidmelodyAppState();
}

class _VoidmelodyAppState extends ConsumerState<VoidmelodyApp> {
  @override
  void initState() {
    super.initState();
    // Keep the app resident in the system tray on desktop platforms.
    Future(() => trayWindowHandler.init());
    // Heal tracks that were imported with broken metadata (e.g. empty titles
    // from flutter_media_metadata's Windows non-ASCII path bug).
    Future(() async {
      try {
        await ref
            .read(trackRepositoryProvider.notifier)
            .repairTracksWithMissingInfo();
      } catch (e) {
        debugPrint('Track metadata repair failed: $e');
      }
    });
    // Restore the equalizer/balance settings and push them onto the freshly
    // created player, which starts with an empty audio filter chain.
    Future(() async {
      try {
        await ref.read(equalizerProvider.notifier).refresh();
      } catch (e) {
        debugPrint('Equalizer restore failed: $e');
      }
    });
    // Kick off a background cloud sync if the user has configured and enabled
    // automatic sync.
    Future(() async {
      try {
        // Give the settings/cloud providers a moment to load persisted state.
        await Future<void>.delayed(const Duration(seconds: 2));
        final cloud = ref.read(cloudSyncProvider);
        if (cloud.isConfigured && cloud.autoSync) {
          await ref.read(cloudSyncProvider.notifier).syncNow();
        }
      } catch (e) {
        debugPrint('Cloud auto-sync failed: $e');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(themeProvider);
    final router = ref.watch(routerProvider);

    return MaterialApp.router(
      title: tr('voidmelody'),
      debugShowCheckedModeBanner: false,
      theme: ref.watch(lightThemeProvider),
      darkTheme: ref.watch(darkThemeProvider),
      themeMode: themeMode,
      routerConfig: router,
      locale: context.locale,
      localizationsDelegates: context.localizationDelegates,
      supportedLocales: context.supportedLocales,
    );
  }
}
