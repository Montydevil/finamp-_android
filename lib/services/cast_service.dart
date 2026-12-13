import 'dart:async';
import 'dart:io';

import 'package:finamp/components/global_snackbar.dart';
import 'package:finamp/models/jellyfin_models.dart';
import 'package:finamp/services/cast_stream_url.dart';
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
  bool _ready = false;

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
        _log.info(
          'Session changed: session=${session != null}, '
          'state=${GoogleCastSessionManager.instance.connectionState}',
        );
        isCasting.value = session != null;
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
    try {
      final handler = GetIt.instance<MusicPlayerBackgroundTask>();
      final item = handler.mediaItem.value;
      final position = handler.playbackState.value.position;
      _log.info('Current item: ${item?.title}, position: $position');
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
      if (item == null) {
        _log.warning('No current media item, nothing to load');
        return;
      }
      final dto = BaseItemDto.fromJson(
        item.extras!['itemJson'] as Map<String, dynamic>,
      );
      final id = dto.id.raw;
      final url = CastStreamUrl.forTrack(id);
      final safeUrl = url.replace(
        queryParameters: {...url.queryParameters, 'api_key': '***'},
      );
      _log.info('Loading media $id from $safeUrl');
      await GoogleCastRemoteMediaClient.instance.loadMedia(
        GoogleCastMediaInformationIOS(
          contentId: id,
          streamType: CastMediaStreamType.buffered,
          contentUrl: url,
          contentType: 'audio/mpeg',
        ),
        autoPlay: true,
        playPosition: position,
        playbackRate: 1.0,
      );
      _log.info('loadMedia completed, pausing local playback');
      await handler.pause();
    } catch (e, st) {
      _log.severe('Casting failed', e, st);
      GlobalSnackbar.error(e);
    }
  }

  void playRemote() => GoogleCastRemoteMediaClient.instance.play();

  void pauseRemote() => GoogleCastRemoteMediaClient.instance.pause();

  Future<void> disconnect() async {
    _log.info('disconnect() called');
    await GoogleCastSessionManager.instance.endSessionAndStopCasting();
    isCasting.value = false;
  }
}
