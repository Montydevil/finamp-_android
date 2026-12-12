import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum UpdateStatus { hidden, available, downloading, ready, failed }

enum UpdateCheckResult { available, upToDate, noApk, unsupported, busy, failed }

class UpdateInfo {
  const UpdateInfo({
    required this.tag,
    required this.version,
    required this.apkUrl,
    required this.sizeBytes,
    required this.notes,
  });

  final String tag;
  final String version;
  final String apkUrl;
  final int sizeBytes;
  final String notes;

  String get sizeLabel => '${(sizeBytes / 1048576).round()} MB';
}

/// Checks GitHub Releases for a newer APK and downloads/installs it.
/// Only active in the GitHub release build, never in Play Store installs.
class AppUpdateService {
  AppUpdateService._();
  static final instance = AppUpdateService._();

  static final _log = Logger('AppUpdateService');
  static const _repo = 'Montydevil/finamp-_android';
  static const _releaseApplicationId = 'com.unicornsonlsd.finamp.glass';
  static const _dismissedKey = 'finamp_update_dismissed_tag';
  static const _minCheckGap = Duration(minutes: 1);

  final status = ValueNotifier<UpdateStatus>(UpdateStatus.hidden);
  final progress = ValueNotifier<double>(0);
  UpdateInfo? info;
  File? _apk;
  bool _checking = false;
  DateTime? _lastCheck;

  /// Checks GitHub for a newer release. Automatic checks run each time the app
  /// is opened or brought back to the foreground, with a short gap between them.
  /// A manual check ignores that gap and shows a dismissed update again.
  Future<UpdateCheckResult> check({bool manual = false}) async {
    if (!Platform.isAndroid) return UpdateCheckResult.unsupported;
    if (status.value == UpdateStatus.downloading || status.value == UpdateStatus.ready) {
      return UpdateCheckResult.available;
    }
    if (_checking) return UpdateCheckResult.busy;
    final last = _lastCheck;
    if (!manual && last != null && DateTime.now().difference(last) < _minCheckGap) {
      return UpdateCheckResult.busy;
    }
    _checking = true;
    _lastCheck = DateTime.now();
    try {
      final pkg = await PackageInfo.fromPlatform();
      if (pkg.packageName != _releaseApplicationId) return UpdateCheckResult.unsupported;

      await _deleteOldApks(pkg.version);

      if (pkg.installerStore == 'com.android.vending') return UpdateCheckResult.unsupported;

      final res = await http
          .get(
            Uri.parse('https://api.github.com/repos/$_repo/releases/latest'),
            headers: {'Accept': 'application/vnd.github+json'},
          )
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) return UpdateCheckResult.failed;

      final json = jsonDecode(res.body) as Map<String, dynamic>;
      final tag = json['tag_name'] as String? ?? '';
      if (!_isNewer(tag, pkg.version)) return UpdateCheckResult.upToDate;

      final assets = ((json['assets'] as List?) ?? const []).cast<Map<String, dynamic>>();
      Map<String, dynamic>? apk;
      for (final a in assets) {
        if ((a['name'] as String? ?? '').endsWith('.apk')) {
          apk = a;
          break;
        }
      }
      if (apk == null) return UpdateCheckResult.noApk;

      final prefs = await SharedPreferences.getInstance();
      if (manual) {
        await prefs.remove(_dismissedKey);
      } else if (prefs.getString(_dismissedKey) == tag) {
        return UpdateCheckResult.upToDate;
      }

      info = UpdateInfo(
        tag: tag,
        version: tag.startsWith('v') ? tag.substring(1) : tag,
        apkUrl: apk['browser_download_url'] as String,
        sizeBytes: (apk['size'] as num?)?.toInt() ?? 0,
        notes: _cleanNotes(json['body'] as String? ?? ''),
      );
      status.value = UpdateStatus.available;
      return UpdateCheckResult.available;
    } catch (e) {
      _log.fine('Update check failed: $e');
      return UpdateCheckResult.failed;
    } finally {
      _checking = false;
    }
  }

  /// Deletes downloaded update APKs for the installed version or older.
  /// An APK for a newer version that is still waiting to be installed is kept.
  Future<void> _deleteOldApks(String installedVersion) async {
    try {
      final dir = await getTemporaryDirectory();
      final pattern = RegExp(r'^finamp-update-(.+)\.apk$');
      await for (final entity in dir.list()) {
        if (entity is! File) continue;
        final match = pattern.firstMatch(entity.uri.pathSegments.last);
        if (match == null) continue;
        if (!_isNewer(match.group(1)!, installedVersion)) {
          await entity.delete();
          _log.fine('Deleted old update file ${entity.path}');
        }
      }
    } catch (e) {
      _log.fine('Could not clean up old update files: $e');
    }
  }

  static String _cleanNotes(String raw) {
    var s = raw.replaceAll('\r\n', '\n');
    s = s.replaceAllMapped(RegExp(r'\[([^\]]+)\]\([^)]+\)'), (m) => m.group(1)!);
    s = s.replaceAll('**', '');
    s = s.replaceAll(RegExp(r'^>\s?', multiLine: true), '');
    s = s.replaceAll(RegExp(r'^#+\s*', multiLine: true), '');
    return s.trim();
  }

  static List<int> _parts(String v) =>
      RegExp(r'\d+').allMatches(v).map((m) => int.parse(m.group(0)!)).take(3).toList();

  static bool _isNewer(String remote, String local) {
    final a = _parts(remote);
    final b = _parts(local);
    for (var i = 0; i < 3; i++) {
      final x = i < a.length ? a[i] : 0;
      final y = i < b.length ? b[i] : 0;
      if (x != y) return x > y;
    }
    return false;
  }

  Future<void> download() async {
    final i = info;
    if (i == null || status.value == UpdateStatus.downloading) return;
    status.value = UpdateStatus.downloading;
    progress.value = 0;
    final client = http.Client();
    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/finamp-update-${i.version}.apk');
      final resp = await client.send(http.Request('GET', Uri.parse(i.apkUrl)));
      if (resp.statusCode != 200) {
        throw HttpException('Download failed (${resp.statusCode})');
      }
      final total = resp.contentLength ?? i.sizeBytes;
      var received = 0;
      var lastReported = 0.0;
      final sink = file.openWrite();
      try {
        await for (final chunk in resp.stream) {
          sink.add(chunk);
          received += chunk.length;
          if (total > 0) {
            final p = (received / total).clamp(0.0, 1.0);
            if (p - lastReported >= 0.005 || p >= 1.0) {
              lastReported = p;
              progress.value = p;
            }
          }
        }
      } finally {
        await sink.close();
      }
      progress.value = 1;
      _apk = file;
      status.value = UpdateStatus.ready;
      await install();
    } catch (e) {
      _log.warning('Update download failed: $e');
      status.value = UpdateStatus.failed;
    } finally {
      client.close();
    }
  }

  Future<void> install() async {
    final f = _apk;
    if (f == null) return;
    await OpenFilex.open(f.path, type: 'application/vnd.android.package-archive');
  }

  Future<void> dismiss() async {
    final i = info;
    if (i != null) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_dismissedKey, i.tag);
    }
    status.value = UpdateStatus.hidden;
  }
}

/// Banner shown at the top of the home screen when a GitHub update is available.
/// The background fills left to right as the APK downloads.
class UpdateBanner extends StatefulWidget {
  const UpdateBanner({super.key});

  @override
  State<UpdateBanner> createState() => _UpdateBannerState();
}

class _UpdateBannerState extends State<UpdateBanner> with WidgetsBindingObserver {
  final _service = AppUpdateService.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_service.check());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_service.check());
    }
  }

  String _subtitle(UpdateStatus status) => switch (status) {
    UpdateStatus.downloading => 'Downloading ${(_service.progress.value * 100).round()}%',
    UpdateStatus.ready => 'Ready to install',
    UpdateStatus.failed => 'Download failed',
    _ => 'Update available',
  };

  String _buttonLabel(UpdateStatus status) => switch (status) {
    UpdateStatus.downloading => '...',
    UpdateStatus.ready => 'Install',
    UpdateStatus.failed => 'Retry',
    _ => 'Update',
  };

  VoidCallback? _onPressed(UpdateStatus status) => switch (status) {
    UpdateStatus.downloading => null,
    UpdateStatus.ready => () => unawaited(_service.install()),
    _ => () => unawaited(_service.download()),
  };

  void _showNotes(UpdateInfo info) {
    unawaited(
      showDialog<void>(
        context: context,
        builder: (context) {
          final theme = Theme.of(context);
          return Dialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 20, 12, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Release notes', style: theme.textTheme.titleLarge),
                              Text(info.version, style: theme.textTheme.bodyMedium),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Close',
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Divider(height: 1),
                    const SizedBox(height: 12),
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.only(right: 12),
                        child: Text(
                          info.notes.isEmpty ? 'No release notes provided.' : info.notes,
                          style: theme.textTheme.bodyLarge,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder<UpdateStatus>(
      valueListenable: _service.status,
      builder: (context, status, _) {
        final info = _service.info;
        if (status == UpdateStatus.hidden || info == null) return const SizedBox.shrink();
        return SafeArea(
          bottom: false,
          child: Material(
            color: scheme.surfaceContainerHigh,
            child: ClipRect(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: ValueListenableBuilder<double>(
                      valueListenable: _service.progress,
                      builder: (context, value, _) => Align(
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: status == UpdateStatus.ready ? 1.0 : value,
                          heightFactor: 1.0,
                          child: ColoredBox(color: scheme.primary.withValues(alpha: 0.35)),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    child: Row(
                      children: [
                        const Icon(Icons.cloud_download_outlined, size: 32),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '${info.version} \u2022 ${info.sizeLabel}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              ValueListenableBuilder<double>(
                                valueListenable: _service.progress,
                                builder: (context, _, _) => Text(
                                  _subtitle(status),
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Release notes',
                          icon: const Icon(Icons.info_outline),
                          onPressed: () => _showNotes(info),
                        ),
                        FilledButton(onPressed: _onPressed(status), child: Text(_buttonLabel(status))),
                        if (status != UpdateStatus.downloading)
                          IconButton(
                            tooltip: 'Dismiss',
                            icon: const Icon(Icons.close),
                            onPressed: () => unawaited(_service.dismiss()),
                          ),
                      ],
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
