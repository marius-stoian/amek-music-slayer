import 'package:package_info_plus/package_info_plus.dart';

/// "1.1.0 (2)", filled in at startup from pubspec.yaml via the platform bundle.
String appVersion = '';
String appVersionShort = '';

Future<void> loadAppVersion() async {
  try {
    final i = await PackageInfo.fromPlatform();
    appVersionShort = i.version;
    appVersion = i.buildNumber.isEmpty ? i.version : '${i.version} (${i.buildNumber})';
  } catch (_) {}
}
