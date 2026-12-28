import 'package:flutter/material.dart';

import 'package:kazumi/bean/settings/settings_detail_scaffold.dart';
import 'package:kazumi/bean/widget/content_section.dart';
import 'package:kazumi/pages/about/about_widgets.dart';
import 'package:kazumi/request/config/api_endpoints.dart';
import 'package:kazumi/bean/widget/symbols.dart';

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) => SettingsDetailScaffold(
        large: true,
        title: const Text('About'),
        body: AboutContent(
          children: [
            const _Header(),
            const SizedBox(height: 28),
            ContentSection.group(
              title: 'Project',
              children: const [
                AboutLinkTile(
                  icon: SF.sparkles,
                  title: 'What\'s new',
                  url: '${ApiEndpoints.sourceUrl}/releases',
                ),
                AboutLinkTile(
                  icon: SF.code,
                  title: 'Source code',
                  url: ApiEndpoints.sourceUrl,
                ),
                AboutLinkTile(
                  icon: SF.bug,
                  title: 'Report a problem',
                  url: '${ApiEndpoints.sourceUrl}/issues',
                ),
              ],
            ),
            const SizedBox(height: 24),
            // Whoever has changed an app under the GPL has to say so, and does
            // in the credits.
            ContentSection.group(
              title: 'Legal',
              children: const [
                AboutLinkTile.route(
                  icon: SF.heart,
                  title: 'Credits',
                  route: '/settings/about/credits',
                ),
                AboutLinkTile(
                  icon: SF.balance,
                  title: 'GPL-3.0 licence',
                  url: 'https://www.gnu.org/licenses/gpl-3.0.html',
                ),
                AboutLinkTile.route(
                  icon: SF.document,
                  title: 'Third-party licences',
                  route: '/settings/about/license',
                ),
              ],
            ),
          ],
        ),
      );
}

class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text('Starumi', style: theme.textTheme.headlineSmall),
          ),
          const SizedBox(height: 4),
          Text(
            'Version ${ApiEndpoints.version}, made by fw-kz',
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          Text(
            'Browse anime, keep track of what you watch, and play your own '
            'videos with live upscaling. Inspired by Kazumi.',
            style: theme.textTheme.bodyLarge,
          ),
        ],
      ),
    );
  }
}
