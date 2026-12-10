import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:finamp/services/music_player_background_task.dart';
import 'package:flutter/services.dart';
import 'package:get_it/get_it.dart';
import 'package:logging/logging.dart';
import 'package:rxdart/rxdart.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Pushes the current track and playback state to the Android home screen widget.
///
/// Values are written to shared_preferences (which Android stores in
/// FlutterSharedPreferences with a "flutter." key prefix). A method channel
/// then asks the native side to redraw the widget, see WidgetChannel.kt.
class HomeWidgetService {
  static final _log = Logger('HomeWidgetService');
  static const _channel = MethodChannel('com.unicornsonlsd.finamp/home_widget');
  static bool _started = false;

  static void start() {
    if (!Platform.isAndroid || _started) return;
    _started = true;

    final handler = GetIt.instance<MusicPlayerBackgroundTask>();
    Rx.combineLatest2<MediaItem?, PlaybackState, (String?, String?, String?, String)>(
          handler.mediaItem,
          handler.playbackState,
          (item, playback) {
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
            return (item?.title, item?.artist, item?.artUri?.toString(), state);
          },
        )
        .distinct()
        .debounceTime(const Duration(milliseconds: 250))
        .listen((snapshot) => unawaited(_push(snapshot)), onError: (Object e) => _log.warning('Widget stream error: $e'));
  }

  static Future<void> _push((String?, String?, String?, String) snapshot) async {
    final (title, artist, artUri, state) = snapshot;
    try {
      final prefs = await SharedPreferences.getInstance();
      // Keep the last track so the widget still shows it when playback stops.
      if (title != null) {
        await prefs.setString('finamp_widget_title', title);
        await prefs.setString('finamp_widget_artist', artist ?? '');
        await prefs.setString('finamp_widget_art_uri', artUri ?? '');
      }
      await prefs.setString('finamp_widget_state', state);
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
}
