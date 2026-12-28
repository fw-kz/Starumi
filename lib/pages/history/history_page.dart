import 'dart:async';

import 'package:flutter/material.dart';
import 'package:kazumi/bean/settings/settings_detail_scaffold.dart';
import 'package:kazumi/bean/widget/glass.dart';
import 'package:kazumi/bean/dialog/app_alert.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/modules/collect/collect_type.dart';
import 'package:kazumi/modules/history/history_module.dart';
import 'package:kazumi/pages/collect/collect_controller.dart';
import 'package:kazumi/pages/history/history_controller.dart';
import 'package:kazumi/pages/history/history_list_view.dart';
import 'package:kazumi/pages/history/history_record_tile.dart';
import 'package:kazumi/pages/videos/play_episode.dart';
import 'package:kazumi/bean/widget/symbols.dart';

class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key, required this.controller});

  final HistoryController controller;

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  bool _editing = false;
  bool _clearing = false;
  final Set<String> _deleting = {};

  @override
  void initState() {
    super.initState();
    widget.controller.init();
  }

  Future<void> _deleteHistory(History history) async {
    if (_clearing || _deleting.contains(history.key)) return;
    setState(() => _deleting.add(history.key));
    try {
      await widget.controller.deleteHistory(history);
      if (mounted && widget.controller.histories.isEmpty) {
        setState(() => _editing = false);
      }
    } catch (_) {
      if (mounted) {
        KazumiDialog.showToast(
          context: context,
          message: 'Couldn\'t delete. Try again later',
        );
      }
    } finally {
      if (mounted) setState(() => _deleting.remove(history.key));
    }
  }

  Future<void> _clearHistory() async {
    if (_clearing || _deleting.isNotEmpty) return;
    final confirmed = await askFirst(
      context,
      title: 'Clear history?',
      message:
          'This deletes all ${widget.controller.histories.length} history items. It can\'t be undone.',
      action: 'Clear all',
      isDestructive: true,
    );
    if (!confirmed || !mounted) return;
    setState(() => _clearing = true);
    try {
      await widget.controller.clearAll();
      if (mounted) setState(() => _editing = false);
    } catch (_) {
      if (mounted) {
        KazumiDialog.showToast(
          context: context,
          message: 'Couldn\'t clear history. Try again later',
        );
      }
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Observer(
      builder: (context) {
        final entries = widget.controller.histories.toList();
        return PopScope(
          canPop: !_editing,
          onPopInvokedWithResult: (didPop, result) {
            if (!didPop && _editing) {
              setState(() => _editing = false);
            }
          },
          child: SettingsDetailScaffold(
            large: true,
            title: const Text('History'),
            actions: [
              if (entries.isNotEmpty) ...[
                if (_editing) ...[
                  GlassIconButton(
                    label: 'Clear all history',
                    onPressed: _clearing || _deleting.isNotEmpty
                        ? null
                        : _clearHistory,
                    icon: SF.trash,
                    symbol: SF.names[SF.trash]!,
                  ),
                  const SizedBox(width: 10),
                ],
                GlassIconButton(
                  label: _editing ? 'Done' : 'Edit history',
                  onPressed: _clearing
                      ? null
                      : () => setState(() => _editing = !_editing),
                  icon: _editing ? SF.check : SF.pencil,
                  symbol: SF.names[_editing ? SF.check : SF.pencil]!,
                ),
                const SizedBox(width: 16),
              ],
            ],
            body: Builder(
              builder: (context) => HistoryListView(
                entries: entries,
                editing: _editing,
                itemBuilder: (history, borderRadius) => _HistoryCard(
                  history: history,
                  borderRadius: borderRadius,
                  editing: _editing,
                  busy: _clearing || _deleting.contains(history.key),
                  onDelete: () => _deleteHistory(history),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _HistoryCard extends StatefulWidget {
  const _HistoryCard({
    required this.history,
    required this.onDelete,
    required this.editing,
    required this.busy,
    required this.borderRadius,
  });

  final History history;
  final bool editing;
  final bool busy;
  final Future<void> Function() onDelete;
  final BorderRadius borderRadius;

  @override
  State<_HistoryCard> createState() => _HistoryCardState();
}

class _HistoryCardState extends State<_HistoryCard> {
  final CollectController _collectController = inject<CollectController>();
  bool _updatingCollect = false;

  void _play() {
    if (widget.editing || widget.busy) return;
    unawaited(
      playEpisode(
        context,
        widget.history.bangumiItem,
        episode: widget.history.lastWatchEpisode,
      ),
    );
  }

  Future<void> _changeCollect(CollectType type) async {
    if (_updatingCollect) return;
    setState(() => _updatingCollect = true);
    try {
      await _collectController.addCollect(
        widget.history.bangumiItem,
        type: type.value,
      );
    } catch (_) {
      KazumiDialog.showToast(
        message: 'Couldn\'t change the status. Try again later',
      );
    } finally {
      if (mounted) setState(() => _updatingCollect = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Observer(
      builder: (context) {
        // getCollectType reads storage, so track the observable list explicitly.
        _collectController.collectibles.length;
        return HistoryRecordTile(
          history: widget.history,
          borderRadius: widget.borderRadius,
          editing: widget.editing,
          busy: widget.busy,
          onPlay: _play,
          onDelete: widget.onDelete,
          onDetails: () => context.pushNamed(
            '/info/',
            arguments: widget.history.bangumiItem,
          ),
          collectType: CollectType.fromValue(
            _collectController.getCollectType(widget.history.bangumiItem),
          ),
          onChangeCollect: _updatingCollect ? null : _changeCollect,
        );
      },
    );
  }
}
