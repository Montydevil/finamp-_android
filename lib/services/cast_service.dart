import 'dart:io';

import 'package:finamp/models/jellyfin_models.dart';
import 'package:finamp/services/cast_stream_url.dart';
import 'package:finamp/services/music_player_background_task.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_chrome_cast/flutter_chrome_cast.dart';
import 'package:get_it/get_it.dart';

class CastService {
  CastService._();
  static final instance = CastService._();

  final isCasting = ValueNotifier<bool>(false);
  bool _ready = false;

  void init() {
    if (_ready || !Platform.isAndroid) return;
    _ready = true;
    GoogleCastContext.instance.setSharedInstanceWithOptions(
      GoogleCastOptionsAndroid(
        appId: GoogleCastDiscoveryCriteria.kDefaultApplicationId,
      ),
    );
    GoogleCastSessionManager.instance.currentSessionStream.listen((session) {
      isCasting.value = session != null;
    });
  }

  Future<void> connect(GoogleCastDevice device) async {
    final handler = GetIt.instance<MusicPlayerBackgroundTask>();
    final item = handler.mediaItem.value;
    final position = handler.playbackState.value.position;
    await GoogleCastSessionManager.instance.startSessionWithDevice(device);
    if (item == null) return;
    await handler.pause();
    final dto = BaseItemDto.fromJson(
      item.extras!['itemJson'] as Map<String, dynamic>,
    );
    final id = dto.id.raw;
    await GoogleCastRemoteMediaClient.instance.loadMedia(
      GoogleCastMediaInformationIOS(
        contentId: id,
        streamType: CastMediaStreamType.BUFFERED,
        contentUrl: CastStreamUrl.forTrack(id),
        contentType: 'audio/mpeg',
      ),
      autoPlay: true,
      playPosition: position,
      playbackRate: 1.0,
    );
  }

  void playRemote() => GoogleCastRemoteMediaClient.instance.play();

  void pauseRemote() => GoogleCastRemoteMediaClient.instance.pause();

  Future<void> disconnect() async {
    await GoogleCastSessionManager.instance.endSessionAndStopCasting();
    isCasting.value = false;
  }
}
