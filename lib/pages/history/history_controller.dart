import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/history/history_module.dart';
import 'package:kazumi/repositories/history_repository.dart';
import 'package:mobx/mobx.dart';

part 'history_controller.g.dart';

class HistoryController = _HistoryController with _$HistoryController;

abstract class _HistoryController with Store {
  _HistoryController(this._historyRepository);

  final IHistoryRepository _historyRepository;

  @observable
  ObservableList<History> histories = ObservableList<History>();

  void init() {
    final temp = _historyRepository.getAllHistories();
    histories.clear();
    histories.addAll(temp);
  }

  Future<void> updateHistory({
    required BangumiItem show,
    required int episode,
    required String episodeName,
    required Duration progress,
    Duration duration = Duration.zero,
  }) async {
    await _historyRepository.updateHistory(
      show: show,
      episode: episode,
      episodeName: episodeName,
      progress: progress,
      duration: duration,
    );
    init();
  }

  History? historyOf(int showId) => _historyRepository.getHistory(showId);

  Progress? findProgress(int showId, int episode) =>
      _historyRepository.findProgress(showId, episode);

  Future<void> deleteHistory(History history) async {
    await _historyRepository.deleteHistory(history);
    init();
  }

  Future<void> clearAll() async {
    await _historyRepository.clearAllHistories();
    histories.clear();
  }
}
