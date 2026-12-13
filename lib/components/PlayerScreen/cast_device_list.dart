import 'package:finamp/services/cast_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_chrome_cast/flutter_chrome_cast.dart';

class CastDeviceList extends StatelessWidget {
  const CastDeviceList({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<GoogleCastDevice>>(
      stream: GoogleCastDiscoveryManager.instance.devicesStream,
      builder: (context, snapshot) {
        final devices = snapshot.data ?? [];
        if (devices.isEmpty) {
          return const Padding(
            padding: EdgeInsets.all(24),
            child: Text('Searching for Cast devices on your network...'),
          );
        }
        return ListView(
          shrinkWrap: true,
          children: [
            for (final device in devices)
              ListTile(
                leading: const Icon(Icons.speaker),
                title: Text(device.friendlyName),
                onTap: () {
                  CastService.instance.connect(device);
                  Navigator.of(context).pop();
                },
              ),
          ],
        );
      },
    );
  }
}
