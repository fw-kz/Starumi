import 'package:flutter_modular/flutter_modular.dart';
import 'package:kazumi/bean/widget/app_tab_bar.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/pages/route_error_page.dart';
import 'package:kazumi/pages/videos/show_videos_page.dart';
import 'package:kazumi/pages/videos/videos_controller.dart';
import 'package:kazumi/pages/videos/videos_page.dart';

final videosModule = createModule(
  path: '/videos',
  register: (c) {
    c
      ..route(
        '/',
        child: (context, state) => TabBarPage(
          child: VideosPage(controller: inject<VideosController>()),
        ),
      )
      ..route(
        '/show',
        child: (context, state) => switch (state.arguments) {
          final BangumiItem show => TabBarPage(
              child: ShowVideosPage(
                show: show,
                controller: inject<VideosController>(),
              ),
            ),
          _ => const RouteErrorPage(
              message: 'These videos can\'t be shown. Go back and open them '
                  'again.'),
        },
      );
  },
);
