import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:voidmelody/data/track_repository.dart';

import 'package:voidmelody/providers/settings_provider.dart';
import 'package:voidmelody/providers/cloud_sync_provider.dart';
import 'package:voidmelody/providers/theme_provider.dart';
import 'package:voidmelody/providers/watch_folder_provider.dart';
import 'package:voidmelody/providers/remote_provider.dart';
import 'package:voidmelody/ui/widgets/equalizer_panel.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:styled_widget/styled_widget.dart';
import 'package:url_launcher/url_launcher.dart';

class SettingsScreen extends HookConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settingsAsync = ref.watch(settingsProvider);
    final watchFoldersAsync = ref.watch(watchFoldersProvider);
    final remoteProvidersAsync = ref.watch(remoteProvidersProvider);

    return Scaffold(
      appBar: AppBar(title: Text('settingsTitle'.tr())),
      body: settingsAsync.when(
        data: (settings) => Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                spacing: 16,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Auto Scan Section
                  Card(
                    margin: EdgeInsets.zero,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'autoScan'.tr(),
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ).padding(horizontal: 16, top: 16),
                        SwitchListTile(
                          title: Text('autoScanMusicLibraries'.tr()),
                          subtitle: Text('autoScanDescription'.tr()),
                          shape: const RoundedRectangleBorder(
                            borderRadius: BorderRadius.all(Radius.circular(8)),
                          ),
                          value: settings.autoScan,
                          onChanged: (value) {
                            ref.read(autoScanProvider.notifier).update(value);
                          },
                        ),
                        SwitchListTile(
                          title: Text('watchForChanges'.tr()),
                          subtitle: Text('watchForChangesDescription'.tr()),
                          shape: const RoundedRectangleBorder(
                            borderRadius: BorderRadius.all(Radius.circular(8)),
                          ),
                          value: settings.watchForChanges,
                          onChanged: (value) {
                            ref
                                .read(watchForChangesProvider.notifier)
                                .update(value);
                          },
                        ),
                        const SizedBox(height: 8),
                      ],
                    ),
                  ),

                  // Watch Folders Section
                  Card(
                    margin: EdgeInsets.zero,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'musicLibraries'.tr(),
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Row(
                                  children: [
                                    IconButton(
                                      onPressed: () =>
                                          _scanLibraries(context, ref),
                                      icon: const Icon(Symbols.refresh),
                                      tooltip: 'scanLibraries'.tr(),
                                      visualDensity: const VisualDensity(
                                        horizontal: -4,
                                        vertical: -4,
                                      ),
                                    ),
                                    IconButton(
                                      onPressed: () =>
                                          _addMusicLibrary(context, ref),
                                      icon: const Icon(Symbols.add),
                                      tooltip: 'addMusicLibrary'.tr(),
                                      visualDensity: const VisualDensity(
                                        horizontal: -4,
                                        vertical: -4,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            Text(
                              'addMusicLibraryDescription'.tr(),
                              style: const TextStyle(
                                color: Colors.grey,
                                fontSize: 14,
                              ),
                            ),
                          ],
                        ).padding(horizontal: 16, top: 16, bottom: 8),
                        watchFoldersAsync.when(
                          data: (folders) => folders.isEmpty
                              ? Text(
                                  'noMusicLibrariesAdded'.tr(),
                                  style: const TextStyle(
                                    color: Colors.grey,
                                    fontSize: 14,
                                  ),
                                ).padding(horizontal: 16, vertical: 8)
                              : Column(
                                  children: folders
                                      .map(
                                        (folder) => ListTile(
                                          title: Text(folder.name),
                                          subtitle: Text(folder.path),
                                          contentPadding: const EdgeInsets.only(
                                            left: 16,
                                            right: 16,
                                          ),
                                          trailing: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Switch(
                                                value: folder.isActive,
                                                onChanged: (value) {
                                                  ref
                                                      .read(
                                                        watchFolderServiceProvider,
                                                      )
                                                      .toggleWatchFolder(
                                                        folder.id,
                                                        value,
                                                      );
                                                },
                                              ),
                                              IconButton(
                                                icon: const Icon(
                                                  Symbols.delete,
                                                ),
                                                onPressed: () {
                                                  ref
                                                      .read(
                                                        watchFolderServiceProvider,
                                                      )
                                                      .removeWatchFolder(
                                                        folder.id,
                                                      );
                                                },
                                              ),
                                            ],
                                          ),
                                        ),
                                      )
                                      .toList(),
                                ),
                          loading: () => const CircularProgressIndicator(),
                          error: (error, _) =>
                              Text('Error loading libraries: $error'),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ),
                  ),

                  // Remote Providers Section
                  Card(
                    margin: EdgeInsets.zero,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'remoteProviders'.tr(),
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Row(
                                  children: [
                                    IconButton(
                                      onPressed: () =>
                                          _indexRemoteProviders(context, ref),
                                      icon: const Icon(Symbols.refresh),
                                      tooltip: 'indexRemoteProviders'.tr(),
                                      visualDensity: const VisualDensity(
                                        horizontal: -4,
                                        vertical: -4,
                                      ),
                                    ),
                                    IconButton(
                                      onPressed: () =>
                                          _addRemoteProvider(context, ref),
                                      icon: const Icon(Symbols.add),
                                      tooltip: 'addRemoteProvider'.tr(),
                                      visualDensity: const VisualDensity(
                                        horizontal: -4,
                                        vertical: -4,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            Text(
                              'remoteProvidersDescription'.tr(),
                              style: const TextStyle(
                                color: Colors.grey,
                                fontSize: 14,
                              ),
                            ),
                          ],
                        ).padding(horizontal: 16, top: 16, bottom: 8),
                        remoteProvidersAsync.when(
                          data: (providers) => providers.isEmpty
                              ? Text(
                                  'noRemoteProvidersAdded'.tr(),
                                  style: const TextStyle(
                                    color: Colors.grey,
                                    fontSize: 14,
                                  ),
                                ).padding(horizontal: 16, vertical: 8)
                              : Column(
                                  children: providers
                                      .map(
                                        (provider) => ListTile(
                                          title: Text(provider.name),
                                          subtitle: Text(provider.serverUrl),
                                          contentPadding: const EdgeInsets.only(
                                            left: 16,
                                            right: 16,
                                          ),
                                          trailing: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Switch(
                                                value: provider.isActive,
                                                onChanged: (value) {
                                                  ref
                                                      .read(
                                                        remoteProviderServiceProvider,
                                                      )
                                                      .toggleRemoteProvider(
                                                        provider.id,
                                                        value,
                                                      );
                                                },
                                              ),
                                              IconButton(
                                                icon: const Icon(
                                                  Symbols.delete,
                                                ),
                                                onPressed: () {
                                                  ref
                                                      .read(
                                                        remoteProviderServiceProvider,
                                                      )
                                                      .removeRemoteProvider(
                                                        provider.id,
                                                      );
                                                },
                                              ),
                                            ],
                                          ),
                                        ),
                                      )
                                      .toList(),
                                ),
                          loading: () => const CircularProgressIndicator(),
                          error: (error, _) =>
                              Text('Error loading providers: $error'),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ),
                  ),

                  // Cloud Sync Section
                  _buildCloudSyncCard(context, ref),

                  // Player Settings Section
                  Card(
                    margin: EdgeInsets.zero,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'playerSettings'.tr(),
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ).padding(horizontal: 16, top: 16),
                        Text(
                          'playerSettingsDescription'.tr(),
                          style: const TextStyle(
                            color: Colors.grey,
                            fontSize: 14,
                          ),
                        ).padding(horizontal: 16, bottom: 8),
                        ListTile(
                          title: Text('defaultPlayerScreen'.tr()),
                          subtitle: Text('defaultPlayerScreenDescription'.tr()),
                          trailing: DropdownButtonHideUnderline(
                            child: DropdownButton<DefaultPlayerScreen>(
                              value: settings.defaultPlayerScreen,
                              onChanged: (DefaultPlayerScreen? value) {
                                if (value != null) {
                                  ref
                                      .read(
                                        defaultPlayerScreenProvider.notifier,
                                      )
                                      .update(value);
                                }
                              },
                              items: DefaultPlayerScreen.values.map((screen) {
                                return DropdownMenuItem(
                                  value: screen,
                                  child: Text(screen.displayName),
                                );
                              }).toList(),
                            ),
                          ),
                        ),
                        ListTile(
                          title: Text('lyricsMode'.tr()),
                          subtitle: Text('lyricsModeDescription'.tr()),
                          trailing: DropdownButtonHideUnderline(
                            child: DropdownButton<LyricsMode>(
                              value: settings.lyricsMode,
                              onChanged: (LyricsMode? value) {
                                if (value != null) {
                                  ref
                                      .read(lyricsModeProvider.notifier)
                                      .update(value);
                                }
                              },
                              items: LyricsMode.values.map((mode) {
                                return DropdownMenuItem(
                                  value: mode,
                                  child: Text(mode.displayName),
                                );
                              }).toList(),
                            ),
                          ),
                        ),
                        ListTile(
                          title: Text('metadataChannel'.tr()),
                          subtitle: Text('metadataChannelDesc'.tr()),
                          trailing: DropdownButtonHideUnderline(
                            child: DropdownButton<MetadataChannel>(
                              value: settings.metadataChannel,
                              onChanged: (MetadataChannel? value) {
                                if (value != null) {
                                  ref
                                      .read(metadataChannelProvider.notifier)
                                      .update(value);
                                }
                              },
                              items: MetadataChannel.values.map((channel) {
                                return DropdownMenuItem(
                                  value: channel,
                                  child: Text(
                                    channel == MetadataChannel.netease
                                        ? 'channelNetease'.tr()
                                        : 'channelQq'.tr(),
                                  ),
                                );
                              }).toList(),
                            ),
                          ),
                        ),
                        ListTile(
                          title: Text('themeMode'.tr()),
                          subtitle: Text('themeModeDescription'.tr()),
                          trailing: DropdownButtonHideUnderline(
                            child: DropdownButton<ThemeMode>(
                              value: settings.themeMode,
                              onChanged: (ThemeMode? value) {
                                if (value != null) {
                                  ref.read(themeProvider.notifier).setThemeMode(
                                    value,
                                  );
                                }
                              },
                              items: [
                                DropdownMenuItem(
                                  value: ThemeMode.system,
                                  child: Text('themeSystem'.tr()),
                                ),
                                DropdownMenuItem(
                                  value: ThemeMode.light,
                                  child: Text('themeLight'.tr()),
                                ),
                                DropdownMenuItem(
                                  value: ThemeMode.dark,
                                  child: Text('themeDark'.tr()),
                                ),
                              ],
                            ),
                          ),
                        ),
                        SwitchListTile(
                          title: Text('continuePlaying'.tr()),
                          subtitle: Text('continuePlayingDescription'.tr()),
                          shape: const RoundedRectangleBorder(
                            borderRadius: BorderRadius.all(Radius.circular(8)),
                          ),
                          value: settings.continuePlays,
                          onChanged: (value) {
                            ref
                                .read(continuePlaysProvider.notifier)
                                .update(value);
                          },
                        ),
                        ListTile(
                          title: Text('equalizer'.tr()),
                          subtitle: Text('equalizerDescription'.tr()),
                          trailing: OutlinedButton(
                            onPressed: () => showEqualizerPanel(context),
                            child: Text('open'.tr()),
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ),
                  ),

                  // App Settings Section
                  Card(
                    margin: EdgeInsets.zero,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'appSettings'.tr(),
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ).padding(horizontal: 16, top: 16),
                        Text(
                          'appSettingsDescription'.tr(),
                          style: const TextStyle(
                            color: Colors.grey,
                            fontSize: 14,
                          ),
                        ).padding(horizontal: 16, bottom: 8),
                        ListTile(
                          title: Text('language'.tr()),
                          subtitle: Text('languageDescription'.tr()),
                          trailing: DropdownButtonHideUnderline(
                            child: DropdownButton<Locale>(
                              value: context.locale,
                              onChanged: (Locale? value) {
                                if (value != null) {
                                  EasyLocalization.of(
                                    context,
                                  )!.setLocale(value);
                                } else {
                                  EasyLocalization.of(context)!.resetLocale();
                                }
                              },
                              items: [
                                DropdownMenuItem(
                                  value: const Locale('en'),
                                  child: Text('english'.tr()),
                                ),
                                DropdownMenuItem(
                                  value: const Locale('zh'),
                                  child: Text('chinese'.tr()),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ),
                  ),

                  // Database Management Section
                  Card(
                    margin: EdgeInsets.zero,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'databaseManagement'.tr(),
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ).padding(horizontal: 16, top: 16),
                        Text(
                          'databaseManagementDescription'.tr(),
                          style: const TextStyle(
                            color: Colors.grey,
                            fontSize: 14,
                          ),
                        ).padding(horizontal: 16, bottom: 8),
                        ListTile(
                          title: Text('resetTrackDatabase'.tr()),
                          subtitle: Text('resetTrackDatabaseDescription'.tr()),
                          trailing: ElevatedButton(
                            onPressed: () => _resetTrackDatabase(context, ref),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.red,
                              foregroundColor: Colors.white,
                            ),
                            child: Text('reset'.tr()),
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ),
                  ),
                  // About Section
                  _buildAboutCard(context),

                  // Gap for mini player
                  const Gap(80),
                ],
              ),
            ),
          ),
        ),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stack) =>
            Center(child: Text('Error loading settings: $error')),
      ),
    );
  }

  Widget _buildCloudSyncCard(BuildContext context, WidgetRef ref) {
    return const _CloudSyncCard();
  }

  Widget _buildAboutCard(BuildContext context) {
    final linkStyle = TextStyle(
      color: Theme.of(context).colorScheme.primary,
      decoration: TextDecoration.underline,
    );

    Widget contributor(String name, String url, {String? roleKey}) {
      return ListTile(
        dense: true,
        leading: const Icon(Symbols.person, size: 20),
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: InkWell(
                onTap: () => _openLink(url),
                child: Text(
                  name,
                  style: linkStyle,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            if (roleKey != null) ...[
              const Gap(8),
              Text(
                '(${'iconDesign'.tr()})',
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ],
          ],
        ),
      );
    }

    return Card(
      margin: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'about'.tr(),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ).padding(horizontal: 16, top: 16),
          FutureBuilder<PackageInfo>(
            future: PackageInfo.fromPlatform(),
            builder: (context, snapshot) {
              final info = snapshot.data;
              return ListTile(
                leading: const Icon(Symbols.info),
                title: Text('version'.tr()),
                subtitle: Text(
                  info == null ? '…' : '${info.version} (${info.buildNumber})',
                ),
              );
            },
          ),
          Text(
            'contributors'.tr(),
            style: const TextStyle(fontSize: 14, color: Colors.grey),
          ).padding(horizontal: 16),
          contributor('luolingy', 'https://github.com/luolingy'),
          contributor('ZhiH', 'https://github.com/ZhiH2333'),
          contributor(
            '符跃 万界',
            'https://qm.qq.com/q/vMovFQlrj2',
            roleKey: 'iconDesign',
          ),
          const Divider(height: 16, indent: 16, endIndent: 16),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('${'originalAuthor'.tr()}：'),
              InkWell(
                onTap: () => _openLink('https://github.com/littlesheep2code'),
                child: Text('littlesheep2code', style: linkStyle),
              ),
            ],
          ).padding(horizontal: 16, bottom: 16),
        ],
      ),
    );
  }

  Future<void> _openLink(String url) async {
    try {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint('Could not open $url: $e');
    }
  }

  void _addMusicLibrary(BuildContext context, WidgetRef ref) {
    FilePicker.platform.getDirectoryPath().then((path) async {
      if (path != null) {
        try {
          final service = ref.read(watchFolderServiceProvider);
          await service.addWatchFolder(path, recursive: true);
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('addedMusicLibrary'.tr(args: [path]))),
            );
          }
        } catch (e) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('errorAddingLibrary'.tr(args: [e.toString()])),
              ),
            );
          }
        }
      }
    });
  }

  void _scanLibraries(BuildContext context, WidgetRef ref) async {
    try {
      final service = ref.read(watchFolderServiceProvider);
      await service.scanWatchFolders();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('librariesScannedSuccessfully'.tr())),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('errorScanningLibraries'.tr(args: [e.toString()])),
          ),
        );
      }
    }
  }

  void _indexRemoteProviders(BuildContext context, WidgetRef ref) async {
    try {
      final service = ref.read(remoteProviderServiceProvider);
      final providersAsync = ref.read(remoteProvidersProvider);

      providersAsync.when(
        data: (providers) async {
          final activeProviders = providers.where((p) => p.isActive).toList();

          if (activeProviders.isEmpty) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('noActiveRemoteProviders'.tr())),
              );
            }
            return;
          }

          for (final provider in activeProviders) {
            try {
              await service.indexRemoteProvider(provider.id);
            } catch (e) {
              debugPrint('Error indexing provider ${provider.name}: $e');
            }
          }

          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'indexedRemoteProviders'.tr(
                    args: [activeProviders.length.toString()],
                  ),
                ),
              ),
            );
          }
        },
        loading: () {
          // Providers are still loading, do nothing
        },
        error: (error, _) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Error loading providers: $error')),
            );
          }
        },
      );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error indexing remote providers: $e')),
        );
      }
    }
  }

  void _addRemoteProvider(BuildContext context, WidgetRef ref) {
    final serverUrlController = TextEditingController();
    final usernameController = TextEditingController();
    final passwordController = TextEditingController();

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('addRemoteProviderDialog'.tr()),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: serverUrlController,
              decoration: InputDecoration(
                labelText: 'serverUrl'.tr(),
                hintText: 'serverUrlHint'.tr(),
              ),
              keyboardType: TextInputType.url,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: usernameController,
              decoration: InputDecoration(labelText: 'username'.tr()),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: passwordController,
              decoration: InputDecoration(labelText: 'password'.tr()),
              obscureText: true,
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
              final serverUrl = serverUrlController.text.trim();
              final username = usernameController.text.trim();
              final password = passwordController.text.trim();

              if (serverUrl.isEmpty || username.isEmpty || password.isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('allFieldsRequired'.tr())),
                );
                return;
              }

              try {
                final service = ref.read(remoteProviderServiceProvider);
                await service.addRemoteProvider(serverUrl, username, password);
                if (context.mounted) {
                  Navigator.of(context).pop();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        'addedRemoteProvider'.tr(args: [serverUrl]),
                      ),
                    ),
                  );
                }
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        'errorAddingProvider'.tr(args: [e.toString()]),
                      ),
                    ),
                  );
                }
              }
            },
            child: Text('add'.tr()),
          ),
        ],
      ),
    );
  }

  void _resetTrackDatabase(BuildContext context, WidgetRef ref) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('resetTrackDatabase'.tr()),
        content: Text('confirmResetTrackDatabase'.tr()),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text('cancel'.tr()),
          ),
          TextButton(
            onPressed: () async {
              Navigator.of(context).pop(); // Close confirmation dialog

              try {
                final repository = ref.read(trackRepositoryProvider.notifier);
                await repository.clearAllTracks();

                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('trackDatabaseReset'.tr())),
                  );
                }
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        'errorResettingDatabase'.tr(args: [e.toString()]),
                      ),
                    ),
                  );
                }
              }
            },
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: Text('reset'.tr()),
          ),
        ],
      ),
    );
  }
}

/// Cloud-sync settings card: sign in to a personal server, run a sync, and
/// toggle startup auto-sync. Implemented as a StatefulWidget (own controllers
/// and busy flag) so it stays self-contained and avoids hook-order pitfalls.
class _CloudSyncCard extends ConsumerStatefulWidget {
  const _CloudSyncCard();

  @override
  ConsumerState<_CloudSyncCard> createState() => _CloudSyncCardState();
}

class _CloudSyncCardState extends ConsumerState<_CloudSyncCard> {
  final _serverCtrl = TextEditingController();
  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _busy = false;
  String? _status;
  bool _seeded = false;

  @override
  void dispose() {
    _serverCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _run(Future<String?> Function() action) async {
    setState(() {
      _busy = true;
      _status = null;
    });
    final err = await action();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _status = err;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(err ?? 'cloudSyncDone'.tr())),
    );
  }

  Widget _statusLine(CloudSyncState cloud) {
    final color = Theme.of(context).colorScheme.error;
    if (_status != null) {
      return Text(_status!, style: TextStyle(color: color));
    }
    if (cloud.lastError != null) {
      return Text(cloud.lastError!, style: TextStyle(color: color));
    }
    if (cloud.lastSyncAt != null) {
      return Text(
        '${'cloudLastSync'.tr()}: ${cloud.lastSyncAt!.toLocal()}',
        style: Theme.of(context).textTheme.bodySmall,
      );
    }
    return const SizedBox.shrink();
  }

  @override
  Widget build(BuildContext context) {
    final cloud = ref.watch(cloudSyncProvider);
    if (!_seeded) {
      _seeded = true;
      _serverCtrl.text = cloud.serverUrl;
      _userCtrl.text = cloud.username;
    }

    return Card(
      margin: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'cloudSync'.tr(),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ).padding(horizontal: 16, top: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'cloudSyncDescription'.tr(),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _serverCtrl,
                  enabled: !cloud.isConfigured,
                  decoration: InputDecoration(
                    labelText: 'cloudServerUrl'.tr(),
                    hintText: 'http://192.168.1.10:8080',
                    border: const OutlineInputBorder(),
                  ),
                ),
                const Gap(12),
                TextField(
                  controller: _userCtrl,
                  enabled: !cloud.isConfigured,
                  decoration: InputDecoration(
                    labelText: 'cloudUsername'.tr(),
                    border: const OutlineInputBorder(),
                  ),
                ),
                const Gap(12),
                if (!cloud.isConfigured)
                  TextField(
                    controller: _passCtrl,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: 'cloudPassword'.tr(),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                const Gap(12),
                if (!cloud.isConfigured)
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: _busy
                            ? null
                            : () => _run(() => ref
                                .read(cloudSyncProvider.notifier)
                                .login(_serverCtrl.text.trim(),
                                    _userCtrl.text.trim(), _passCtrl.text)),
                        icon: const Icon(Icons.login),
                        label: Text('cloudLogin'.tr()),
                      ),
                      OutlinedButton.icon(
                        onPressed: _busy
                            ? null
                            : () => _run(() => ref
                                .read(cloudSyncProvider.notifier)
                                .register(_serverCtrl.text.trim(),
                                    _userCtrl.text.trim(), _passCtrl.text)),
                        icon: const Icon(Icons.person_add),
                        label: Text('cloudRegister'.tr()),
                      ),
                    ],
                  )
                else
                  Row(
                    children: [
                      FilledButton.icon(
                        onPressed: (_busy || cloud.syncing)
                            ? null
                            : () => _run(() async {
                                  final r = await ref
                                      .read(cloudSyncProvider.notifier)
                                      .syncNow();
                                  return r?.error;
                                }),
                        icon: cloud.syncing
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.sync),
                        label: Text('cloudSyncNow'.tr()),
                      ),
                      const Gap(12),
                      TextButton.icon(
                        onPressed: _busy
                            ? null
                            : () => ref
                                .read(cloudSyncProvider.notifier)
                                .logout(),
                        icon: const Icon(Icons.logout),
                        label: Text('cloudSignOut'.tr()),
                      ),
                    ],
                  ),
                if (cloud.isConfigured) ...[
                  const Gap(8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('cloudAutoSync'.tr()),
                    value: cloud.autoSync,
                    onChanged: (v) =>
                        ref.read(cloudSyncProvider.notifier).setAutoSync(v),
                  ),
                  _statusLine(cloud),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
