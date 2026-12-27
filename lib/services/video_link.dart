import 'package:dio/dio.dart';
import 'package:kazumi/request/core/dio_factory.dart';
import 'package:kazumi/services/video_files.dart';
import 'package:kazumi/utils/episode_number.dart';

enum LinkCheck {
  fine,

  /// It leads to a page to look at, and the player needs the video itself.
  webPage,
  unreachable,
}

/// The address of a video that plays from where it is.
abstract final class VideoLink {
  /// Reads what was typed or pasted. Null when that isn't a web address.
  static Uri? read(String text) {
    final trimmed = text.trim();
    // An address in a home network is often written without its beginning.
    final whole = trimmed.contains('://');
    final address = Uri.tryParse(whole ? trimmed : 'http://$trimmed');
    if (address == null || !const {'http', 'https'}.contains(address.scheme)) {
      return null;
    }
    final host = address.host;
    return host.isNotEmpty && (whole || host.contains('.')) ? address : null;
  }

  /// The episode the last part of [address] speaks of.
  static int? episodeIn(Uri address) {
    final name = address.pathSegments.lastOrNull ?? '';
    return name.isEmpty ? null : episodeNumberIn(name);
  }

  /// Asks for the first byte of what is at [address].
  static Future<LinkCheck> check(Uri address) async {
    final cancel = CancelToken();
    try {
      final response = await DioFactory.downloadDio
          .getUri<ResponseBody>(
            address,
            cancelToken: cancel,
            options: Options(
              responseType: ResponseType.stream,
              headers: {'range': 'bytes=0-0'},
            ),
          )
          .timeout(const Duration(seconds: 10));
      final type = response.headers.value('content-type') ?? '';
      // Some servers call everything they have a page.
      final named = VideoFiles.isVideo(address.path) ||
          address.path.toLowerCase().endsWith('.m3u8');
      return type.contains('html') && !named
          ? LinkCheck.webPage
          : LinkCheck.fine;
    } catch (_) {
      return LinkCheck.unreachable;
    } finally {
      // A server that doesn't know ranges would send all of it.
      cancel.cancel();
    }
  }
}
