import 'package:finamp/services/cast_service.dart';
import 'package:flutter/material.dart';

class CastControls extends StatelessWidget {
  const CastControls({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          leading: const Icon(Icons.play_arrow),
          title: const Text('Play'),
          onTap: CastService.instance.playRemote,
        ),
        ListTile(
          leading: const Icon(Icons.pause),
          title: const Text('Pause'),
          onTap: CastService.instance.pauseRemote,
        ),
        ListTile(
          leading: const Icon(Icons.cast_connected),
          title: const Text('Disconnect'),
          onTap: () {
            CastService.instance.disconnect();
            Navigator.of(context).pop();
          },
        ),
      ],
    );
  }
}
