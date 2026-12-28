import 'package:flutter/material.dart';

import 'package:kazumi/bean/settings/settings_detail_scaffold.dart';
import 'package:kazumi/bean/widget/content_section.dart';
import 'package:kazumi/pages/about/about_widgets.dart';
import 'package:kazumi/request/config/api_endpoints.dart';
import 'package:kazumi/bean/widget/symbols.dart';

class CreditsPage extends StatelessWidget {
  const CreditsPage({super.key});

  @override
  Widget build(BuildContext context) => SettingsDetailScaffold(
        large: true,
        title: const Text('Credits'),
        body: AboutContent(
          children: [
            ContentSection.group(
              title: 'Contributions',
              children: const [
                AboutLinkTile(
                  icon: SF.code,
                  title: 'Kazumi',
                  subtitle: 'Starumi is based on it, and modified',
                  url: ApiEndpoints.kazumiUrl,
                ),
                AboutLinkTile(
                  icon: SF.people,
                  title: 'The people who made Kazumi',
                  url: '${ApiEndpoints.kazumiUrl}/graphs/contributors',
                ),
                AboutLinkTile(
                  icon: SF.palette,
                  title: 'Vesper',
                  subtitle: 'Design inspiration',
                  url: 'https://github.com/DjangoCustard225/Vesper',
                ),
              ],
            ),
            const SizedBox(height: 24),
            ContentSection.group(
              title: 'Services',
              children: const [
                AboutLinkTile(
                  icon: SF.book,
                  title: 'AniList',
                  subtitle: 'Show info',
                  url: 'https://anilist.co',
                ),
                AboutLinkTile(
                  icon: SF.title,
                  title: 'ani.zip, TheTVDB and Metahub',
                  subtitle: 'Title artwork',
                  url: 'https://www.thetvdb.com',
                ),
                AboutLinkTile(
                  icon: SF.next,
                  title: 'AniSkip',
                  subtitle: 'Where openings and endings are',
                  url: 'https://aniskip.com',
                ),
                AboutLinkTile(
                  icon: SF.imageSearch,
                  title: 'trace.moe',
                  subtitle: 'Image search',
                  url: 'https://trace.moe',
                ),
              ],
            ),
            const SizedBox(height: 24),
            ContentSection.group(
              title: 'Open-source projects',
              children: const [
                AboutLinkTile(
                  icon: SF.app,
                  title: 'Flutter',
                  subtitle: 'App framework',
                  url: 'https://flutter.dev',
                ),
                AboutLinkTile(
                  icon: SF.playCircle,
                  title: 'media-kit',
                  subtitle: 'Video playback',
                  url: 'https://github.com/media-kit/media-kit',
                ),
                AboutLinkTile(
                  icon: SF.sparkles,
                  title: 'Anime4K',
                  subtitle: 'Live upscaling',
                  url: 'https://github.com/bloc97/Anime4K',
                ),
                AboutLinkTile(
                  icon: SF.sync,
                  title: 'Syncplay',
                  subtitle: 'Synced playback',
                  url: 'https://github.com/Syncplay/syncplay',
                ),
                AboutLinkTile(
                  icon: SF.branch,
                  title: 'XpathSelector',
                  subtitle: 'XPath parsing',
                  url: 'https://github.com/simonkimi/xpath_selector',
                ),
                AboutLinkTile(
                  icon: SF.playCircle,
                  title: 'avbuild',
                  subtitle: 'Non-standard stream support',
                  url: 'https://github.com/wang-bin/avbuild',
                ),
                AboutLinkTile(
                  icon: SF.storage,
                  title: 'Hive CE',
                  subtitle: 'Local storage',
                  url: 'https://github.com/IO-Design-Team/hive_ce',
                ),
              ],
            ),
          ],
        ),
      );
}
