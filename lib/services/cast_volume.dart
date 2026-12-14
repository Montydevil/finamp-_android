import 'package:flutter/foundation.dart';
import 'package:flutter_chrome_cast/flutter_chrome_cast.dart';
import 'package:logging/logging.dart';

class CastVolume {
  CastVolume._();
  static final instance = CastVolume._();
  static final _log = Logger('CastVolume');

  final volume = ValueNotifier<double>(0.5);

  void refresh() {
    try {
      final value = (GoogleCastSessionManager.instance as dynamic).deviceVolume;
      if (value is num) {
        volume.value = value.toDouble().clamp(0.0, 1.0).toDouble();
      }
    } catch (e) {
      _log.info('Could not read cast volume: $e');
    }
  }

  Future<void> set(double value) async {
    volume.value = value;
    try {
      await (GoogleCastSessionManager.instance as dynamic).setDeviceVolume(value);
      _log.info('Cast volume set to $value');
    } catch (e, st) {
      _log.severe('Setting cast volume failed', e, st);
    }
  }
}
