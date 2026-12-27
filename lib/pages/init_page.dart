import 'dart:async';
import 'package:flutter/material.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/pages/router.dart';
import 'package:kazumi/services/sync/bangumi_sync_service.dart';
import 'package:kazumi/services/sync/webdav.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:kazumi/pages/collect/collect_controller.dart';
import 'package:kazumi/pages/modules/modules_controller.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/shaders/shader_asset_service.dart';
import 'package:kazumi/pages/popular/discover_controller.dart';
import 'package:kazumi/pages/popular/discover_store.dart';
import 'package:kazumi/pages/videos/videos_controller.dart';

class InitPage extends StatefulWidget {
  const InitPage({
    super.key,
    required this.collectController,
    required this.shaderAssetService,
    required this.videosController,
    required this.modulesController,
    required this.discoverStore,
  });

  final CollectController collectController;
  final ShaderAssetService shaderAssetService;
  final VideosController videosController;
  final ModulesController modulesController;
  final DiscoverStore discoverStore;

  @override
  State<InitPage> createState() => _InitPageState();
}

class _InitPageState extends State<InitPage> {
  CollectController get collectController => widget.collectController;
  ShaderAssetService get shaderAssetService => widget.shaderAssetService;

  @override
  void initState() {
    super.initState();
    unawaited(_initializeApp());
  }

  Future<void> _initializeApp() async {
    _migrateStorage();
    _loadShaders();
    _webDavInit();
    _bangumiInit();
    final discover = widget.discoverStore.prepare(DiscoverController.opening);
    try {
      await widget.videosController.init();
    } catch (e) {
      KazumiLogger().e('InitPage: videosController.init() failed', error: e);
    }
    try {
      await widget.modulesController.init();
    } catch (e) {
      KazumiLogger().e('InitPage: modulesController.init() failed', error: e);
    }
    await discover;

    if (!mounted) {
      return;
    }
    if (!GStorage.getSetting(SettingsKeys.onboardingCompleted)) {
      context.navigate('/onboarding');
      return;
    }

    context.navigate(startupPage());
  }

  // migrate collect from old version (favorites)
  Future<void> _migrateStorage() async {
    await collectController.migrateCollect();
  }

  Future<void> _loadShaders() async {
    await shaderAssetService.copyShadersToExternalDirectory();
  }

  Future<void> _webDavInit() async {
    bool webDavEnable = await GStorage.getSetting(SettingsKeys.webDavEnable);
    bool webDavEnableHistory =
        await GStorage.getSetting(SettingsKeys.webDavEnableHistory);
    if (webDavEnable) {
      var webDav = WebDav();
      KazumiLogger().i('WebDav: Starting WebDav initialization');
      try {
        await webDav.init();
        if (webDavEnableHistory) {
          try {
            await webDav.syncHistory();
            KazumiLogger().i('WebDav: Completed syncing watch history');
          } catch (e, stackTrace) {
            KazumiLogger().w(
              'WebDav: automatic watch history sync failed',
              error: e,
              stackTrace: stackTrace,
            );
          }
        }
      } catch (e, stackTrace) {
        KazumiLogger().w(
          'WebDav: automatic initialization failed',
          error: e,
          stackTrace: stackTrace,
        );
      }
    }
  }

  Future<void> _bangumiInit() async {
    final bangumiEnable = GStorage.getSetting(SettingsKeys.bangumiSyncEnable);
    if (bangumiEnable) {
      final bangumi = BangumiSyncService();
      KazumiLogger().i('Bangumi: Starting Bangumi initialization');
      try {
        await bangumi.ping();
      } catch (e) {
        KazumiLogger().w(
          'Bangumi: initialization failed; keeping sync enabled for retry',
          error: e,
        );
        KazumiDialog.showToast(
          message:
              'Bangumi isn\'t connected. Your sync settings were kept: ${BangumiSyncService.describeError(e)}',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return const LoadingWidget();
  }
}

class LoadingWidget extends StatelessWidget {
  const LoadingWidget({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(body: Container());
  }
}
