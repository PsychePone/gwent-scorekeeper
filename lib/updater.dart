// Self-update from GitHub Releases.
//
// CI publishes a release tagged `v1.0.<build>` for every push to main, with
// the signed APK attached. On launch the app compares <build> with its own
// build number. Android downloads and opens the installer (same signing key,
// so it installs over the current version). iOS cannot self-install outside
// the App Store, so it opens the release page instead.
import 'dart:convert';
import 'dart:io';

import 'package:ota_update/ota_update.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

const repo = 'PsychePone/gwent-scorekeeper';

class Release {
  final String tag;
  final int build;
  final String? apkUrl;
  final String pageUrl;
  Release(this.tag, this.build, this.apkUrl, this.pageUrl);
}

class Updater {
  static String version = '';
  static int build = 0;

  static Future<void> init() async {
    final info = await PackageInfo.fromPlatform();
    version = info.version;
    build = int.tryParse(info.buildNumber) ?? 0;
  }

  /// Release channel: "main", or a branch such as "card-icons" whose
  /// builds are published as pre-releases tagged `v1.0.N-branch`.
  static const channel = String.fromEnvironment('CHANNEL', defaultValue: 'main');

  /// Returns a newer release, or null when up to date or offline.
  static Future<Release?> check() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final main = channel == 'main';
      final req = await client.getUrl(Uri.parse(
          'https://api.github.com/repos/$repo/releases${main ? '/latest' : '?per_page=30'}'));
      req.headers.set('Accept', 'application/vnd.github+json');
      req.headers.set('User-Agent', 'gwent-scorekeeper');
      final res = await req.close().timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      final body = jsonDecode(await res.transform(utf8.decoder).join());
      // Branch builds only update from releases of the same branch.
      final j = main
          ? body as Map<String, dynamic>
          : (body as List).cast<Map<String, dynamic>>().where((r) => (r['tag_name'] as String).endsWith('-$channel')).firstOrNull;
      if (j == null) return null;
      final tag = j['tag_name'] as String;
      final b = int.tryParse(tag.split('-').first.split('.').last) ?? 0;
      if (b <= build) return null;
      String? apk;
      for (final a in (j['assets'] as List).cast<Map<String, dynamic>>()) {
        if ((a['name'] as String).endsWith('.apk')) apk = a['browser_download_url'] as String;
      }
      return Release(tag, b, apk, j['html_url'] as String);
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Android: download + install. Elsewhere: open the release page.
  /// Yields download progress 0–100; throws on failure.
  static Stream<int> install(Release r) async* {
    if (!Platform.isAndroid || r.apkUrl == null) {
      await launchUrl(Uri.parse(r.pageUrl), mode: LaunchMode.externalApplication);
      return;
    }
    await for (final e in OtaUpdate().execute(r.apkUrl!, destinationFilename: 'gwent-scorekeeper.apk')) {
      switch (e.status) {
        case OtaStatus.DOWNLOADING:
          yield int.tryParse(e.value ?? '') ?? 0;
        case OtaStatus.INSTALLING:
        case OtaStatus.INSTALLATION_DONE:
          yield 100;
        case OtaStatus.ALREADY_RUNNING_ERROR:
          break;
        default:
          throw Exception(e.value ?? e.status.name);
      }
    }
  }
}
