import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:finamp/components/global_snackbar.dart';
import 'package:finamp/models/jellyfin_models.dart';
import 'package:finamp/services/cast_stream_url.dart';
import 'package:finamp/services/finamp_settings_helper.dart';
import 'package:finamp/services/finamp_user_helper.dart';
import 'package:finamp/services/music_player_background_task.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_chrome_cast/flutter_chrome_cast.dart';
import 'package:get_it/get_it.dart';
import 'package:logging/logging.dart';

class CastService {
  CastService._();
  static final instance = CastService._();
  static final _log = Logger('CastService');

  final isCasting = ValueNotifier<bool>(false);
  // Name of the output the user picked in the output menu (null = this phone).
  final castRouteName = ValueNotifier<String?>(null);
  bool _ready = false;
  bool _connecting = false;
  bool _loaded = false;

  StreamSubscription<MediaItem?>? _itemSub;
  StreamSubscription<PlaybackState>? _stateSub;
  StreamSubscription<dynamic>? _remoteSub;
  PlaybackState? _prevState;
  String? _castItemId;
  bool? _lastPlaying;
  double? _savedVolume;
  DateTime _lastLocalCommand = DateTime.fromMillisecondsSinceEpoch(0);

  // Queue bookkeeping for Next/Previous on the Cast screen.
  final List<String> _castQueueIds = [];
  String? _remoteContentId;
  String? _followingContentId;
  bool _loadingQueue = false;
  DateTime _lastQueueLoad = DateTime.fromMillisecondsSinceEpoch(0);

  MusicPlayerBackgroundTask get _handler =>
      GetIt.instance<MusicPlayerBackgroundTask>();

  void init() {
    _log.info('init() called, ready=$_ready, android=${Platform.isAndroid}');
    if (_ready || !Platform.isAndroid) return;
    _ready = true;
    try {
      GoogleCastContext.instance.setSharedInstanceWithOptions(
        GoogleCastOptionsAndroid(
          appId: GoogleCastDiscoveryCriteria.kDefaultApplicationId,
        ),
      );
      _log.info('Cast context created');
      GoogleCastDiscoveryManager.instance.startDiscovery();
      _log.info('Discovery started');
    } catch (e, st) {
      _log.severe('Cast init failed', e, st);
    }
    GoogleCastSessionManager.instance.currentSessionStream.listen(
      (session) {
        final state = GoogleCastSessionManager.instance.connectionState;
        _log.info('Session changed: session=${session != null}, state=$state');
        isCasting.value = session != null;
        if (session == null) {
          _loaded = false;
          _stopMirroring();
          return;
        }
        if (!_connecting && !_loaded && state == GoogleCastConnectState.connected) {
          _log.info('Session started outside connect(), loading current media');
          unawaited(_loadCurrent());
        }
      },
      onError: (Object e, StackTrace st) =>
          _log.severe('Session stream error', e, st),
    );
    GoogleCastRemoteMediaClient.instance.mediaStatusStream.listen(
      (status) => _log.info('Media status: $status'),
      onError: (Object e, StackTrace st) =>
          _log.severe('Media status stream error', e, st),
    );
  }

  Future<void> connect(GoogleCastDevice device) async {
    _log.info('connect() called for device: $device');
    _connecting = true;
    try {
      final manager = GoogleCastSessionManager.instance;
      _log.info('Starting session, state=${manager.connectionState}');
      final started = await manager.startSessionWithDevice(device);
      _log.info('startSessionWithDevice returned: $started');
      for (var i = 0; i < 20; i++) {
        _log.info('Waiting for session ($i), state=${manager.connectionState}');
        if (manager.connectionState == GoogleCastConnectState.connected) {
          break;
        }
        await Future.delayed(const Duration(milliseconds: 500));
      }
      if (manager.connectionState != GoogleCastConnectState.connected) {
        throw Exception(
          'Cast session did not connect (state=${manager.connectionState})',
        );
      }
      _log.info('Session connected');
      await _loadCurrent();
    } catch (e, st) {
      _log.severe('Casting failed', e, st);
      GlobalSnackbar.error(e);
    } finally {
      _connecting = false;
    }
  }

  Future<void> _loadCurrent() async {
    _loaded = true;
    try {
      final handler = _handler;
      final item = handler.mediaItem.value;
      final position = handler.playbackState.value.position;
      _log.info('Current item: ${item?.title}, position: $position');
      if (item == null) {
        _log.warning('No current media item, nothing to load');
        _loaded = false;
        return;
      }
      await _loadItem(item, position, handler.playbackState.value.playing);
      _startMirroring(item);
    } catch (e, st) {
      _loaded = false;
      _log.severe('Loading media on the cast device failed', e, st);
      GlobalSnackbar.error(e);
    }
  }

  // Album art URL the Cast device can fetch: prefer the item's own http(s)
  // artwork, otherwise build the Jellyfin primary image URL. The API key is
  // added because the speaker cannot send the app's auth header.
  Uri? _artUrl(MediaItem item, String id) {
    final user = GetIt.instance<FinampUserHelper>().currentUser;
    if (user == null) return null;
    var art = item.artUri;
    if (art == null || !art.scheme.startsWith('http')) {
      final base = user.baseURL.toString().replaceAll(RegExp(r'/+$'), '');
      art = Uri.parse(
        '$base/Items/$id/Images/Primary?maxHeight=640&maxWidth=640',
      );
    }
    if (!art.queryParameters.containsKey('api_key')) {
      art = art.replace(
        queryParameters: {...art.queryParameters, 'api_key': user.accessToken},
      );
    }
    return art;
  }

  // The Jellyfin item id, which is also the Cast contentId.
  String? _contentId(MediaItem? item) {
    final json = item?.extras?['itemJson'];
    if (json is! Map<String, dynamic>) return null;
    return BaseItemDto.fromJson(json).id.raw;
  }

  GoogleCastMediaInformationIOS _mediaInfo(MediaItem item, String id) {
    final url = CastStreamUrl.forTrack(id);
    final art = _artUrl(item, id);
    final details = [
      if (item.artist != null && item.artist!.isNotEmpty) item.artist!,
      if (item.album != null && item.album!.isNotEmpty) item.album!,
    ].join(' - ');
    return GoogleCastMediaInformationIOS(
      contentId: id,
      streamType: CastMediaStreamType.buffered,
      contentUrl: url,
      contentType: 'audio/mpeg',
      metadata: GoogleCastGenericMediaMetadata(
        title: item.title,
        subtitle: details.isEmpty ? null : details,
        images: art == null
            ? null
            : [GoogleCastImage(url: art, height: 640, width: 640)],
      ),
    );
  }

  // Loads the current track together with its previous and next neighbours as
  // a Cast queue, so the Cast screen shows working Next/Previous buttons.
  Future<void> _loadItem(MediaItem item, Duration position, bool autoPlay) async {
    final queue = _handler.queue.value;
    final idx = queue.indexWhere((m) => m.id == item.id);
    final window = <MediaItem>[];
    if (idx > 0) window.add(queue[idx - 1]);
    window.add(item);
    if (idx >= 0 && idx + 1 < queue.length) window.add(queue[idx + 1]);

    final queueItems = <GoogleCastQueueItem>[];
    final ids = <String>[];
    var startIndex = 0;
    for (final m in window) {
      final id = _contentId(m);
      if (id == null) continue;
      if (m.id == item.id) startIndex = queueItems.length;
      ids.add(id);
      queueItems.add(
        GoogleCastQueueItem(
          mediaInformation: _mediaInfo(m, id),
          autoPlay: m.id == item.id ? autoPlay : true,
          preLoadTime: const Duration(seconds: 15),
        ),
      );
    }
    if (queueItems.isEmpty) {
      throw Exception('Current track has no Jellyfin item data');
    }
    _log.info(
      'Loading cast queue of ${queueItems.length} (start=$startIndex, autoPlay=$autoPlay), title=${item.title}',
    );
    _loadingQueue = true;
    _lastLocalCommand = DateTime.now();
    _lastQueueLoad = DateTime.now();
    try {
      await GoogleCastRemoteMediaClient.instance.queueLoadItems(
        queueItems,
        options: GoogleCastQueueLoadOptions(
          startIndex: startIndex,
          playPosition: position,
        ),
      );
      _castQueueIds
        ..clear()
        ..addAll(ids);
      _remoteContentId = ids[startIndex];
      _followingContentId = null;
    } finally {
      _loadingQueue = false;
    }
    _log.info('queueLoadItems completed');
  }

  // The Cast screen's Next/Previous moved the receiver to another track in its
  // queue; move Finamp's queue the same way.
  void _followRemoteSkip(String contentId) {
    final handler = _handler;
    final queue = handler.queue.value;
    final cur = queue.indexWhere((m) => m.id == handler.mediaItem.value?.id);
    final target = queue.indexWhere((m) => _contentId(m) == contentId);
    if (cur < 0 || target < 0 || target == cur) return;
    _followingContentId = contentId;
    if (target == cur + 1) {
      _log.info('Cast screen skipped to next track');
      handler.skipToNext();
    } else if (target == cur - 1) {
      _log.info('Cast screen skipped to previous track');
      handler.skipToPrevious();
    } else {
      _log.info('Cast screen moved $cur -> $target, jumping');
      handler.skipToQueueItem(target);
    }
  }

  // After the receiver moved on by itself, keep the track after the new
  // current one in its queue so Next keeps working.
  Future<void> _extendCastQueue(MediaItem current) async {
    final queue = _handler.queue.value;
    final idx = queue.indexWhere((m) => m.id == current.id);
    if (idx < 0 || idx + 1 >= queue.length) return;
    final next = queue[idx + 1];
    final id = _contentId(next);
    if (id == null || _castQueueIds.contains(id)) return;
    _castQueueIds.add(id);
    await GoogleCastRemoteMediaClient.instance.queueInsertItems([
      GoogleCastQueueItem(
        mediaInformation: _mediaInfo(next, id),
        preLoadTime: const Duration(seconds: 15),
      ),
    ]);
  }

  // The local player keeps running silently as the queue and clock, so the
  // phone UI, notification and auto-advance keep working. Everything the user
  // does to it is mirrored onto the Cast device.
  void _startMirroring(MediaItem item) {
    _stopMirroring(restoreVolume: false);
    final handler = _handler;
    _savedVolume ??= FinampSettingsHelper.finampSettings.currentVolume;
    handler.setVolume(0.0);
    _castItemId = item.id;
    _prevState = handler.playbackState.value;
    _lastPlaying = _prevState?.playing;
    _log.info('Mirroring started, local volume muted');

    _itemSub = handler.mediaItem.listen((next) {
      if (next == null || next.id == _castItemId) return;
      _castItemId = next.id;
      final nextContentId = _contentId(next);
      if (nextContentId != null && nextContentId == _remoteContentId) {
        // The Cast device is already on this track (skipped on its screen).
        _followingContentId = null;
        unawaited(
          _extendCastQueue(next).catchError((Object e, StackTrace st) {
            _log.warning('Extending cast queue failed: $e');
          }),
        );
        return;
      }
      _log.info('Track changed to ${next.title}, loading on cast device');
      unawaited(
        _loadItem(next, Duration.zero, handler.playbackState.value.playing)
            .catchError((Object e, StackTrace st) {
          _log.severe('Loading next track failed', e, st);
          GlobalSnackbar.error(e);
        }),
      );
    });

    _stateSub = handler.playbackState.listen((state) {
      final prev = _prevState;
      _prevState = state;
      if (state.playing != _lastPlaying) {
        _lastPlaying = state.playing;
        _lastLocalCommand = DateTime.now();
        if (state.playing) {
          playRemote();
        } else {
          pauseRemote();
        }
      }
      if (prev != null && _castItemId == handler.mediaItem.value?.id) {
        final elapsed = state.updateTime.difference(prev.updateTime);
        final expected = prev.updatePosition +
            (prev.playing ? elapsed * prev.speed : Duration.zero);
        final jump = (state.updatePosition - expected).abs();
        if (jump > const Duration(seconds: 2)) {
          _log.info('Seek detected to ${state.updatePosition}');
          _lastLocalCommand = DateTime.now();
          GoogleCastRemoteMediaClient.instance.seek(
            GoogleCastMediaSeekOption(position: state.updatePosition),
          );
        }
      }
    });

    _remoteSub = GoogleCastRemoteMediaClient.instance.mediaStatusStream.listen((
      status,
    ) {
      if (status == null) return;

      // Next/Previous pressed on the Cast screen: the receiver's current track
      // changed without us asking for it.
      final remoteId = status.mediaInformation?.contentId;
      if (remoteId != null &&
          !_loadingQueue &&
          DateTime.now().difference(_lastQueueLoad) > const Duration(seconds: 5) &&
          _castQueueIds.contains(remoteId) &&
          remoteId != _remoteContentId &&
          remoteId != _followingContentId) {
        _remoteContentId = remoteId;
        if (remoteId != _contentId(handler.mediaItem.value)) {
          _followRemoteSkip(remoteId);
        }
      }

      if (DateTime.now().difference(_lastLocalCommand) <
          const Duration(seconds: 3)) {
        return;
      }
      final localPlaying = handler.playbackState.value.playing;
      if (status.playerState == CastMediaPlayerState.paused && localPlaying) {
        _log.info('Cast device paused, pausing local player');
        _lastPlaying = false;
        handler.pause();
      } else if (status.playerState == CastMediaPlayerState.playing &&
          !localPlaying) {
        _log.info('Cast device resumed, resuming local player');
        _lastPlaying = true;
        handler.play();
      }
    });
  }

  void _stopMirroring({bool restoreVolume = true}) {
    final wasMirroring = _itemSub != null;
    _itemSub?.cancel();
    _stateSub?.cancel();
    _remoteSub?.cancel();
    _itemSub = null;
    _stateSub = null;
    _remoteSub = null;
    _castItemId = null;
    _castQueueIds.clear();
    _remoteContentId = null;
    _followingContentId = null;
    if (restoreVolume && _savedVolume != null) {
      try {
        _handler.setVolume(_savedVolume!);
      } catch (e) {
        _log.warning('Restoring local volume failed: $e');
      }
      _savedVolume = null;
    }
    if (wasMirroring) _log.info('Mirroring stopped');
  }

  void playRemote() => GoogleCastRemoteMediaClient.instance.play();

  void pauseRemote() => GoogleCastRemoteMediaClient.instance.pause();

  Future<void> disconnect() async {
    _log.info('disconnect() called');
    _stopMirroring();
    castRouteName.value = null;
    try {
      await GoogleCastSessionManager.instance.endSessionAndStopCasting();
    } catch (e, st) {
      _log.severe('Ending cast session failed', e, st);
    }
    isCasting.value = false;
  }
}
