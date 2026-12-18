import 'dart:io';

import 'package:app_links/app_links.dart';
import 'package:audio_session/audio_session.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import 'core/version.dart';
import 'server/home_server_service.dart';
import 'services/library_service.dart';
import 'services/lyrics_service.dart';
import 'services/metadata_service.dart';
import 'services/player_service.dart';
import 'services/settings_service.dart';
import 'ui/home_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  if (Platform.isIOS) {
    // Keep playing with the screen locked / app in the background.
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());
  }

  await loadAppVersion();
  final settings = SettingsService();
  await settings.init();
  final library = LibraryService();
  await library.init();
  final lyrics = LyricsService(Directory(p.join(library.dataDir.path, 'lyrics')));
  lyrics.cacheEpoch = settings.lyricsCacheEpoch;
  lyrics.enabled.removeWhere((x) => settings.disabledLyricsProviders.contains(x.name));
  final meta = MetadataService(library)..getSongBpmKey = settings.getSongBpmKey;
  final player = PlayerService(library);
  await player.init(settings.sound, savedVolume: settings.volume);
  final server = HomeServerService(library);
  lyrics.remoteSource = server.lyricsFor;
  library.playlistHook = server.pushPlaylist;
  await server.init();

  // Scanning the server's QR code with the iPhone camera opens
  // amekslayer://pair?... in this app: pair straight away.
  if (Platform.isIOS || Platform.isAndroid || Platform.isMacOS) {
    final links = AppLinks();
    String? lastLink;
    Future<void> handle(Uri u) async {
      final s = u.toString();
      if (u.scheme != 'amekslayer' || u.host != 'pair' || s == lastLink) return;
      lastLink = s;
      toast('Pairing with your home server…');
      final err = await server.pair(s);
      toast(err ?? 'Paired! ${server.status}');
    }

    links.getInitialLink().then((u) => u == null ? null : handle(u)).catchError((_) {});
    links.uriLinkStream.listen(handle, onError: (_) {});
  }

  // When the song changes: fetch its lyrics and song info.
  String? lastId;
  player.addListener(() {
    final t = player.current;
    if (t == null || t.id == lastId) return;
    lastId = t.id;
    lyrics.loadFor(t, online: settings.autoFetchLyrics);
    if (settings.autoFetchMetadata) meta.fetch(t);
  });

  runApp(MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: settings),
      ChangeNotifierProvider.value(value: library),
      ChangeNotifierProvider.value(value: lyrics),
      ChangeNotifierProvider.value(value: meta),
      ChangeNotifierProvider.value(value: player),
      ChangeNotifierProvider.value(value: server),
    ],
    child: const SlayerApp(),
  ));
}

final messengerKey = GlobalKey<ScaffoldMessengerState>();

void toast(String text) {
  // The app may still be starting when a pairing link arrives.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    messengerKey.currentState?.showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 5)));
  });
  WidgetsBinding.instance.scheduleFrame();
}

class SlayerApp extends StatelessWidget {
  const SlayerApp({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();
    return MaterialApp(
      title: 'Amek Music Slayer v$appVersionShort',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: messengerKey,
      theme: settings.skin.toTheme(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(settings.uiScale)),
        child: child!,
      ),
      home: const HomeShell(),
    );
  }
}
