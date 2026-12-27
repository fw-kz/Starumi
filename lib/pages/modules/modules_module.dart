import 'package:flutter_modular/flutter_modular.dart';
import 'package:kazumi/pages/modules/module_page.dart';
import 'package:kazumi/pages/modules/modules_controller.dart';
import 'package:kazumi/pages/modules/modules_page.dart';
import 'package:kazumi/pages/route_error_page.dart';

final modulesModule = createModule(
  path: '/modules',
  register: (c) {
    c
      ..route(
        '/',
        child: (context, state) =>
            ModulesPage(controller: inject<ModulesController>()),
      )
      ..route(
        '/module',
        child: (context, state) => switch (state.arguments) {
          final String id => ModulePage(
              moduleId: id,
              controller: inject<ModulesController>(),
            ),
          _ => const RouteErrorPage(
              message: 'This module can\'t be shown. Go back and open it '
                  'again.'),
        },
      );
  },
);
