import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:logging/logging.dart';

class CastVolume {
  CastVolume._();
  static final instance = CastVolume._();
  static final _log = Logger('CastVolume');
  static const _channel = MethodChannel('com.unicornsonlsd.finamp/output_switcher');

  final volume = ValueNotifier<double>(0.5);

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
    volume.value = value;
    try {
      await _channel.invokeMethod<void>('setRouteVolume', {'volume': value});
      _log.info('Route volume set to $value');
    } catch (e, st) {
      _log.severe('Setting route volume failed', e, st);
    }
  }
}
