import 'dart:io';

import 'package:finamp/components/PlayerScreen/cast_controls.dart';
import 'package:finamp/components/PlayerScreen/cast_device_list.dart';
import 'package:finamp/services/cast_service.dart';
import 'package:flutter/material.dart';

class CastButton extends StatefulWidget {
  const CastButton({super.key});

  @override
  State<CastButton> createState() => _CastButtonState();
}

class _CastButtonState extends State<CastButton> {
  @override
  void initState() {
    super.initState();
    CastService.instance.init();
  }

  void _openPicker() {
    showModalBottomSheet<void>(
      context: context,
      builder: (context) => SafeArea(
        child: ValueListenableBuilder<bool>(
          valueListenable: CastService.instance.isCasting,
          builder: (context, casting, _) =>
              casting ? const CastControls() : const CastDeviceList(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!Platform.isAndroid) return const SizedBox.shrink();
    return ValueListenableBuilder<bool>(
      valueListenable: CastService.instance.isCasting,
      builder: (context, casting, _) => IconButton(
        tooltip: 'Cast to device',
        visualDensity: VisualDensity.compact,
        icon: Icon(casting ? Icons.cast_connected : Icons.cast),
        onPressed: _openPicker,
      ),
    );
  }
}
