import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:logging/logging.dart';

class CastVolume {
  CastVolume._();
  static final instance = CastVolume._();
  static final _log = Logger('CastVolume');
  static const _channel = MethodChannel('com.unicornsonlsd.finamp/output_switcher');

  final volume = ValueNotifier<double>(0.5);

  Timer? _pollTimer;
  DateTime _lastSet = DateTime.fromMillisecondsSinceEpoch(0);

  // Keeps the value in sync with the Cast device while the output menu is
  // open, e.g. when the phone's volume keys are used. Skipped briefly after the
  // slider itself changed the volume so the thumb does not jump back.
  void startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(milliseconds: 400), (_) {
      if (DateTime.now().difference(_lastSet) < const Duration(milliseconds: 1500)) return;
      refresh();
    });
  }

  void stopPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  Future<void> refresh() async {
    try {
      final value = await _channel.invokeMethod<double>('getRouteVolume');
      if (value != null) {
        volume.value = value.clamp(0.0, 1.0).toDouble();
      }
    } catch (e) {
      _log.info('Could not read route volume: $e');
    }
  }

  Future<void> set(double value) async {
    _lastSet = DateTime.now();
    volume.value = value;
    try {
      await _channel.invokeMethod<void>('setRouteVolume', {'volume': value});
      _log.info('Route volume set to $value');
    } catch (e, st) {
      _log.severe('Setting route volume failed', e, st);
    }
  }
}
