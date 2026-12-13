import 'package:finamp/services/finamp_user_helper.dart';
import 'package:get_it/get_it.dart';

class CastStreamUrl {
  static Uri forTrack(String itemId) {
    final user = GetIt.instance<FinampUserHelper>().currentUser!;
    final base = user.baseURL.toString().replaceAll(RegExp(r'/+$'), '');
    return Uri.parse('$base/Audio/$itemId/universal').replace(
      queryParameters: {
        'UserId': user.id.toString(),
        'api_key': user.accessToken,
        'Container': 'mp3,aac,flac,ogg,opus',
        'TranscodingContainer': 'mp3',
        'AudioCodec': 'mp3',
      },
    );
  }
}
