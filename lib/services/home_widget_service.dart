import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:app_links/app_links.dart';
import 'package:audio_service/audio_service.dart';
import 'package:finamp/models/finamp_models.dart';
import 'package:finamp/models/jellyfin_models.dart';
import 'package:finamp/services/downloads_service.dart';
import 'package:finamp/services/finamp_settings_helper.dart';
import 'package:finamp/services/finamp_user_helper.dart';
import 'package:finamp/services/item_by_id_provider.dart';
import 'package:finamp/services/item_helper.dart';
import 'package:finamp/services/jellyfin_api_helper.dart';
import 'package:finamp/services/music_player_background_task.dart';
import 'package:finamp/services/playback_history_service.dart';
import 'package:finamp/services/queue_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:get_it/get_it.dart';
import 'package:logging/logging.dart';
import 'package:rxdart/rxdart.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef _WidgetSnapshot = (String?, String?, String?, String, bool, String);

/// Pushes the current track, playback state and recent sources to the Android home screen widget.
class HomeWidgetService {
  static final _log = Logger('HomeWidgetService');
  static const _channel = MethodChannel('com.unicornsonlsd.finamp/home_widget');
  static bool _started = false;

  static const _maxRecents = 9;
  static final Map<String, Map<String, String>> _recentCache = {};
  static String _lastRecentsJson = '';

  /// Only these Jellyfin item types are shown as recents.
  static const _allowedRecentTypes = {'MusicAlbum', 'MusicArtist', 'Playlist'};
  static final Set<String> _rejectedRecents = {};

  static String? _lastLink;
  static DateTime _lastLinkTime = DateTime.fromMillisecondsSinceEpoch(0);

  static _WidgetSnapshot _snapshotOf(MediaItem? item, PlaybackState playback) {
    final String state;
    if (item == null) {
      state = 'none';
    } else if (playback.processingState == AudioProcessingState.idle) {
      state = 'stopped';
    } else if (playback.playing) {
      state = 'playing';
    } else {
      state = 'paused';
    }
    final isShuffled = playback.shuffleMode == AudioServiceShuffleMode.all;
    final repeat = switch (playback.repeatMode) {
      AudioServiceRepeatMode.one => 'one',
      AudioServiceRepeatMode.all || AudioServiceRepeatMode.group => 'all',
      _ => 'none',
    };
    return (item?.title, item?.artist, item?.artUri?.toString(), state, isShuffled, repeat);
  }

  static void start() {
    if (!Platform.isAndroid || _started) return;
    _started = true;

    // Commands sent by the home screen widget (shuffle / repeat buttons).
    _channel.setMethodCallHandler(_onNativeCall);

    final handler = GetIt.instance<MusicPlayerBackgroundTask>();
    Rx.combineLatest2<MediaItem?, PlaybackState, _WidgetSnapshot>(handler.mediaItem, handler.playbackState, _snapshotOf)
        .distinct()
        .debounceTime(const Duration(milliseconds: 250))
        .listen((snapshot) => unawaited(_push(snapshot)), onError: (Object e) => _log.warning('Widget stream error: $e'));

    _listenForLinks();

    unawaited(
      Future<void>.delayed(const Duration(seconds: 8), () async {
        try {
          final prefs = await SharedPreferences.getInstance();
          await _updateRecents(prefs);
          await prefs.setString('finamp_widget_tick', DateTime.now().microsecondsSinceEpoch.toString());
          await _channel.invokeMethod<void>('update');
        } catch (e) {
          _log.warning('Initial widget recents refresh failed: $e');
        }
      }),
    );
  }

  static Future<dynamic> _onNativeCall(MethodCall call) async {
    switch (call.method) {
      case 'toggleShuffle':
        await _toggleShuffle();
        return null;
      case 'toggleRepeat':
        await _toggleRepeat();
        return null;
      default:
        throw MissingPluginException('Unknown widget command ${call.method}');
    }
  }

  static Future<void> _toggleShuffle() async {
    final handler = GetIt.instance<MusicPlayerBackgroundTask>();
    final isShuffled = handler.playbackState.value.shuffleMode == AudioServiceShuffleMode.all;
    await handler.setShuffleMode(isShuffled ? AudioServiceShuffleMode.none : AudioServiceShuffleMode.all);
    await _pushCurrentSoon(handler);
  }

  static Future<void> _toggleRepeat() async {
    final handler = GetIt.instance<MusicPlayerBackgroundTask>();
    final nextMode = switch (handler.playbackState.value.repeatMode) {
      AudioServiceRepeatMode.none => AudioServiceRepeatMode.all,
      AudioServiceRepeatMode.all || AudioServiceRepeatMode.group => AudioServiceRepeatMode.one,
      _ => AudioServiceRepeatMode.none,
    };
    await handler.setRepeatMode(nextMode);
    await _pushCurrentSoon(handler);
  }

  /// Pushes the latest state straight away so the widget icon changes without waiting for other events.
  static Future<void> _pushCurrentSoon(MusicPlayerBackgroundTask handler) async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await _push(_snapshotOf(handler.mediaItem.value, handler.playbackState.value));
  }

  static Future<void> _push(_WidgetSnapshot snapshot) async {
    final (title, artist, artUri, state, isShuffled, repeat) = snapshot;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (title != null) {
        await prefs.setString('finamp_widget_title', title);
        await prefs.setString('finamp_widget_artist', artist ?? '');
        await prefs.setString('finamp_widget_art_uri', artUri ?? '');
      }
      await prefs.setString('finamp_widget_state', state);
      await prefs.setBool('finamp_widget_shuffle', isShuffled);
      await prefs.setString('finamp_widget_repeat', repeat);
      await _updateRecents(prefs);
      await prefs.setString('finamp_widget_tick', DateTime.now().microsecondsSinceEpoch.toString());
    } catch (e) {
      _log.warning('Failed to save home screen widget state: $e');
      return;
    }
    try {
      await _channel.invokeMethod<void>('update');
    } catch (e) {
      _log.warning('Failed to request home screen widget redraw: $e');
    }
  }

  static String? _sourceItemId(QueueItemSource source) {
    final item = source.item;
    if (item != null) {
      final dynamic type = item.type;
      return type?.toString() == 'Audio' ? null : item.id.raw;
    }
    return source.wantsItem ? source.id : null;
  }

  static Future<void> _updateRecents(SharedPreferences prefs) async {
    String status;
    try {
      final queueService = GetIt.instance<QueueService>();
      final ids = <String>[];
      void add(String? id) {
        if (id != null && id.isNotEmpty && !ids.contains(id)) ids.add(id);
      }

      final currentQueue = queueService.getQueue();
      if (currentQueue.trackCount > 0) add(_sourceItemId(currentQueue.source));

      final history = GetIt.instance<PlaybackHistoryService>().history;
      for (final entry in history.reversed) {
        add(_sourceItemId(entry.item.source));
      }

      for (final queue in queueService.getRecentQueueHistory()) {
        add(_sourceItemId(queue.source));
      }

      final entries = <Map<String, String>>[];
      for (final id in ids) {
        final entry = await _recentEntry(id);
        if (entry != null) entries.add(entry);
        if (entries.length >= _maxRecents) break;
      }

      status = 'candidates=${ids.length} shown=${entries.length} history=${history.length}';
      final json = jsonEncode(entries);
      if (json != _lastRecentsJson) {
        _lastRecentsJson = json;
        await prefs.setString('finamp_widget_recents', json);
      }
    } catch (e) {
      final text = e.toString();
      status = 'error: ${text.length > 80 ? text.substring(0, 80) : text}';
      _log.warning('Could not update widget recents: $e');
    }
    await prefs.setString('finamp_widget_recents_status', status);
  }

  static Future<Map<String, String>?> _recentEntry(String id) async {
    if (_rejectedRecents.contains(id)) return null;
    final cached = _recentCache[id];
    if (cached != null && (cached['image'] ?? '').isNotEmpty) return cached;
    try {
      final container = GetIt.instance<ProviderContainer>();
      final item = await container.read(itemByIdProvider(BaseItemId(id)).future);
      if (item == null) return null;
      final dynamic type = item.type;
      if (!_allowedRecentTypes.contains(type?.toString())) {
        _rejectedRecents.add(id);
        return null;
      }
      final image = await _imagePath(item);
      final entry = {'id': id, 'name': item.name ?? '', 'image': image ?? ''};
      _recentCache[id] = entry;
      return entry;
    } catch (e) {
      _log.fine('Could not load widget recent $id: $e');
      return cached;
    }
  }

  static Future<String?> _imagePath(BaseItemDto item) async {
    final downloaded = GetIt.instance<DownloadsService>().getImageDownload(item: item)?.file;
    if (downloaded != null) return downloaded.path;
    if (item.imageId == null || FinampSettingsHelper.finampSettings.isOffline) return null;
    final url = GetIt.instance<JellyfinApiHelper>().getImageUrl(item: item, maxWidth: 200, maxHeight: 200);
    if (url == null) return null;
    final file = await DefaultCacheManager().getSingleFile(
      url.toString(),
      key: 'widget-${item.id.raw}-200',
      headers: GetIt.instance<FinampUserHelper>().authorizationHeaders,
    );
    return file.path;
  }

  static void _listenForLinks() {
    final links = AppLinks();
    links.uriLinkStream.listen((uri) => unawaited(_handleLink(uri)), onError: (Object e) => _log.warning('Link stream error: $e'));
    unawaited(
      Future<void>(() async {
        try {
          final initial = await links.getInitialLink();
          if (initial != null) await _handleLink(initial);
        } catch (e) {
          _log.fine('No initial link: $e');
        }
      }),
    );
  }

  static Future<void> _handleLink(Uri uri) async {
    if (uri.host != 'widget') return;

    // Action links: finamp://widget/toggleShuffle, finamp://widget/toggleRepeat
    if (uri.pathSegments.isNotEmpty && uri.pathSegments.first == 'toggleShuffle') {
      await _toggleShuffle();
      return;
    }

    if (uri.pathSegments.isNotEmpty && uri.pathSegments.first == 'toggleRepeat') {
      await _toggleRepeat();
      return;
    }

    if (uri.pathSegments.length < 2 || uri.pathSegments.first != 'play') return;

    final now = DateTime.now();
    if (_lastLink == uri.toString() && now.difference(_lastLinkTime) < const Duration(seconds: 5)) return;
    _lastLink = uri.toString();
    _lastLinkTime = now;

    try {
      final queueService = GetIt.instance<QueueService>();
      await queueService.initialQueueLoaded;
      final item = await GetIt.instance<ProviderContainer>().read(itemByIdProvider(BaseItemId(uri.pathSegments[1])).future);
      if (item == null) {
        _log.warning('Widget tile item ${uri.pathSegments[1]} could not be loaded');
        return;
      }
      await queueService.startPlayback(
        items: await loadChildTracksFromBaseItem(item: item, sortConfig: SortAndFilterConfiguration.defaultForItem(item)),
        source: QueueItemSource.fromBaseItem(item),
        order: FinampPlaybackOrder.linear,
      );
    } catch (e) {
      _log.warning('Failed to play widget tile: $e');
    }
  }
}
