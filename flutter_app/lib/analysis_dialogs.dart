import 'package:flutter/material.dart';

import 'ai_segments.dart';
import 'analysis_service.dart';
import 'language.dart';
import 'marks.dart';
import 'omakase.dart';

String _time(int milliseconds) {
  final total = milliseconds ~/ 1000;
  return '${(total ~/ 60).toString().padLeft(2, '0')}:'
      '${(total % 60).toString().padLeft(2, '0')}.'
      '${(milliseconds % 1000).toString().padLeft(3, '0')}';
}

String _seconds(int milliseconds) => (milliseconds / 1000).toStringAsFixed(1);

/// 解析の開始条件。競技とフレーム間隔を選ぶ。
class AnalysisRequest {
  const AnalysisRequest(this.sportId, this.intervalMs,
      {this.reanalyze = false, this.useTricks = false});
  final bool useTricks;
  final String sportId;
  final int intervalMs;

  /// 保存済みの結果があっても解析し直すか。
  final bool reanalyze;

  /// 点数が欠けている場合は null。検出0件とは区別し、競技の点数で代用しない。
  List<ProposedSegment>? proposalsFor(AnalysisResult result,
      SportModel sport, int durationMs, double? trickThreshold) {
    return proposalsFromAnalysis(
        result: result,
        sport: sport,
        useTricks: useTricks,
        trickThreshold: trickThreshold,
        durationMs: durationMs);
  }
}

class AnalysisStartDialog extends StatefulWidget {
  const AnalysisStartDialog(
      {super.key,
      required this.sportId,
      this.allowTricks = false,
      this.initialUseTricks = false,
      this.savedHasTricks = false,
      this.savedSportId,
      this.savedIntervalMs,
      this.intervalMs = 1000,
      this.title,
      this.confirmLabel,
      this.note});

  factory AnalysisStartDialog.omakase(OmakaseSettings omakase) =>
      AnalysisStartDialog(
        sportId: omakase.sportId,
        allowTricks: true,
        initialUseTricks: omakase.useTricks,
        intervalMs: omakase.intervalMs,
        title: tr('おまかせモード', 'Auto Mode'),
        confirmLabel: tr('ONにする', 'Enable'),
        note: tr(
            'ONの間に「動画を追加…」で追加した動画を、この条件で1本ずつ解析して区間を入れます。'
                '保存はしません。すでに一覧にある動画は対象外です。',
            'New videos will be analyzed one at a time using these settings. '
                'Existing videos are skipped. Review and save the clips yourself.'));

  final String sportId;
  final int intervalMs;

  /// おまかせモードの設定にも使う。
  final String? title;
  final String? confirmLabel;
  final String? note;

  /// 保存済み結果がある場合の競技と間隔（ない場合は null）。
  final String? savedSportId;
  final bool allowTricks;
  final bool initialUseTricks;
  final bool savedHasTricks;
  final int? savedIntervalMs;
  @override
  State<AnalysisStartDialog> createState() => _AnalysisStartDialogState();
}

class _AnalysisStartDialogState extends State<AnalysisStartDialog> {
  late String sportId = widget.sportId;
  late int intervalMs = widget.savedIntervalMs ?? widget.intervalMs;
  late bool useTricks = widget.initialUseTricks &&
      widget.allowTricks && marksSupported(widget.sportId);

  bool get hasSaved =>
      widget.savedSportId == sportId &&
      widget.savedIntervalMs == intervalMs &&
      (!useTricks || widget.savedHasTricks);

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title ?? tr('AI解析', 'AI Analysis')),
        content: SingleChildScrollView(
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
              Text(tr('競技', 'Sport'),
                  style: TextStyle(fontWeight: FontWeight.w700)),
              Wrap(spacing: 8, children: [
                for (final id in sportModelIds)
                  ChoiceChip(
                      label: Text(id),
                      selected: id == sportId,
                      onSelected: (_) => setState(() {
                            sportId = id;
                            if (!marksSupported(id)) useTricks = false;
                          })),
              ]),
              if (widget.allowTricks && marksSupported(sportId)) ...[
                const SizedBox(height: 12),
                Text(tr('区間の決め方', 'Find clips by'),
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                Wrap(spacing: 8, children: [
                  ChoiceChip(
                      label: Text(tr('競技', 'Sport')),
                      selected: !useTricks,
                      onSelected: (_) => setState(() => useTricks = false)),
                  ChoiceChip(
                      label: Text(tr('トリック', 'Tricks')),
                      selected: useTricks,
                      onSelected: (_) => setState(() => useTricks = true)),
                ]),
                if (useTricks)
                  Text(tr('トリックの前後に各1秒を加え、重なる区間をまとめます。',
                      'Include 1 second on each side of a trick and merge overlapping clips.'),
                      style: const TextStyle(fontSize: 12)),
              ],
              const SizedBox(height: 12),
              Text(tr('フレーム間隔', 'Frame interval'),
                  style: TextStyle(fontWeight: FontWeight.w700)),
              Wrap(spacing: 8, children: [
                for (final value in [1000, 2000])
                  ChoiceChip(
                      label:
                          Text(tr('${value ~/ 1000}秒', '${value ~/ 1000} s')),
                      selected: value == intervalMs,
                      onSelected: (_) => setState(() => intervalMs = value)),
              ]),
              Text(
                  tr('2秒にすると時間はおよそ半分、区間の切れ目は粗くなります。',
                      'A 2-second interval roughly halves processing time but gives less precise boundaries.'),
                  style: TextStyle(fontSize: 12, color: Colors.blueGrey)),
              if (widget.note != null) ...[
                const SizedBox(height: 12),
                Text(widget.note!, style: const TextStyle(fontSize: 12)),
              ],
              if (hasSaved) ...[
                const SizedBox(height: 12),
                Text(
                    tr('この条件の解析結果が保存されています。すぐに区間を作れます。',
                        'Saved results are available for these settings.'),
                    style: TextStyle(fontSize: 12, color: Color(0xff147d55))),
              ],
            ])),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('キャンセル', 'Cancel'))),
          if (hasSaved)
            TextButton(
                onPressed: () => Navigator.pop(context,
                    AnalysisRequest(sportId, intervalMs,
                        reanalyze: true, useTricks: useTricks)),
                child: Text(tr('解析し直す', 'Analyze Again'))),
          FilledButton(
              onPressed: () =>
                  Navigator.pop(context, AnalysisRequest(sportId, intervalMs,
                      useTricks: useTricks)),
              child: Text(hasSaved
                  ? tr('保存済みを使う', 'Use Saved Results')
                  : widget.confirmLabel ?? tr('解析する', 'Analyze'))),
        ],
      );
}

/// 解析中の進捗と中止。
class AnalysisProgressDialog extends StatelessWidget {
  const AnalysisProgressDialog(
      {super.key,
      required this.done,
      required this.total,
      required this.cancelling,
      required this.onCancel,
      this.heading});
  final int done;

  /// おまかせで何本目を処理中かなど。
  final String? heading;
  final int total;
  final bool cancelling;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) => AlertDialog(
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          if (heading != null) ...[
            Text(heading!, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
          ],
          Text(cancelling
              ? tr('中止しています…（処理中の1枚が終わるまで待っています）',
                  'Stopping after the current frame…')
              : total > 0
                  ? tr(
                      '$done / $total 枚を解析中', 'Analyzing frame $done of $total')
                  : tr('解析を準備しています…', 'Preparing analysis…')),
          const SizedBox(height: 12),
          LinearProgressIndicator(
              value: total > 0 ? (done / total).clamp(0.0, 1.0) : null),
        ]),
        actions: [
          TextButton(
              onPressed: cancelling ? null : onCancel,
              child: Text(tr('中止', 'Stop'))),
        ],
      );
}

/// 解析結果。ここから提案区間を一覧へ追加できる。
class AnalysisResultDialog extends StatelessWidget {
  const AnalysisResultDialog(
      {super.key,
      required this.result,
      required this.segments,
      required this.sportId,
      required this.fromSaved,
      this.useTricks = false,
      this.otherCounts = const {},
      this.onApply});
  final AnalysisResult result;
  final List<ProposedSegment> segments;
  final String sportId;

  /// 保存済みの結果から作った提案か。
  final bool fromSaved;
  final bool useTricks;

  /// 他の競技モデルで採点した場合の提案数（キーは競技ID）。
  final Map<String, int> otherCounts;
  final VoidCallback? onApply;

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(result.cancelled
            ? tr('AI解析を中止しました', 'Analysis stopped')
            : tr('AI解析の結果', 'Analysis results')),
        content: SingleChildScrollView(
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
              Text(useTricks
                  ? tr('トリック特化モデル（前後各1秒）', 'Trick model (1 s on each side)')
                  : tr('競技モデル：$sportId', 'Sport model: $sportId')),
              Text(tr(
                  '解析したフレーム：${result.frames}枚（動画の長さ ${_time(result.durationMs)}）',
                  'Frames: ${result.frames} (duration: ${_time(result.durationMs)})')),
              if (result.frames >= 2)
                Text(tr(
                    '実際の間隔：約${(result.averageIntervalMs / 1000).toStringAsFixed(1)}秒',
                    'Actual interval: about ${(result.averageIntervalMs / 1000).toStringAsFixed(1)} s')),
              if (result.cancelled)
                Text(
                    tr('中止したため、途中までの結果です。',
                        'Partial results because analysis was stopped.'),
                    style: TextStyle(color: Color(0xffa33a3a))),
              if (result.truncated)
                Text(
                    tr('上限に達したため、途中で打ち切りました。',
                        'Analysis stopped at the processing limit.'),
                    style: TextStyle(color: Color(0xffa33a3a))),
              if (fromSaved)
                Text(tr('保存済みの解析結果を使いました。', 'Using saved results.'),
                    style: TextStyle(fontSize: 12, color: Color(0xff147d55)))
              else ...[
                const SizedBox(height: 10),
                Text(tr('所要時間', 'Processing time'),
                    style: TextStyle(fontWeight: FontWeight.w700)),
                Text(tr(
                    '合計：${_seconds(result.totalMs)}秒'
                        '（${result.probeMs > 0 ? '下調べ ${_seconds(result.probeMs)}秒 ／ ' : ''}'
                        '取り出し ${_seconds(result.extractMs)}秒 ／ 推論 ${_seconds(result.inferMs)}秒）',
                    'Total: ${_seconds(result.totalMs)} s ('
                        '${result.probeMs > 0 ? 'Probe: ${_seconds(result.probeMs)} s / ' : ''}'
                        'Extraction: ${_seconds(result.extractMs)} s / Inference: ${_seconds(result.inferMs)} s)')),
                Text(tr(
                    '動画1分あたり：約${result.secondsPerVideoMinute.toStringAsFixed(1)}秒',
                    'Per minute of video: about ${result.secondsPerVideoMinute.toStringAsFixed(1)} s')),
              ],
              const SizedBox(height: 10),
              Text(
                  tr('提案された区間：${segments.length}個',
                      'Suggested clips: ${segments.length}'),
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              if (useTricks && segments.isEmpty)
                Text(tr('トリックが見つかりませんでした。既存の区間はそのままです。',
                    'No tricks found. Existing clips are unchanged.')),
              for (final segment in segments.take(20))
                Text(tr(
                    '　${_time(segment.startMs)} 〜 ${_time(segment.endMs)}'
                        '（${_seconds(segment.lengthMs)}秒・平均${segment.meanScore.toStringAsFixed(2)}）',
                    '　${_time(segment.startMs)} 〜 ${_time(segment.endMs)}'
                        '(${_seconds(segment.lengthMs)} s, average ${segment.meanScore.toStringAsFixed(2)})')),
              if (segments.length > 20)
                Text(tr('　ほか${segments.length - 20}個',
                    '  and ${segments.length - 20} more')),
              if (otherCounts.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(tr('他の競技モデルでの提案数', 'Suggestions from other sport models'),
                    style: TextStyle(fontWeight: FontWeight.w700)),
                for (final entry in otherCounts.entries)
                  Text(tr('　${entry.key}：${entry.value}個',
                      '  ${entry.key}: ${entry.value}')),
                Text(
                    tr('合わないモデルを選ぶと0個や全体が1区間になります。撮り方に近いものを選んでください。',
                        'Choose the model closest to your footage. A poor match may return no clips or the entire video.'),
                    style: TextStyle(fontSize: 12, color: Colors.blueGrey)),
              ],
              const SizedBox(height: 10),
              Text(
                  tr('追加すると、区間として編集・保存できます。元動画は変更しません。',
                      'Add clips to edit and save them. Your original video stays intact.'),
                  style: TextStyle(fontSize: 12, color: Colors.blueGrey)),
            ])),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('閉じる', 'Close'))),
          FilledButton(
              onPressed: segments.isEmpty || onApply == null
                  ? null
                  : () {
                      Navigator.pop(context);
                      onApply!();
                    },
              child: Text(tr('区間として追加', 'Add Suggested Clips'))),
        ],
      );
}

/// おまかせの結果一覧。動画ごとに何をしたかを示す。
class OmakaseResultDialog extends StatelessWidget {
  const OmakaseResultDialog(
      {super.key, required this.sportId, required this.outcomes,
      this.useTricks = false});
  final bool useTricks;
  final String sportId;
  final List<OmakaseOutcome> outcomes;

  @override
  Widget build(BuildContext context) {
    final added = outcomes.where((o) => o.status == OmakaseStatus.added).length;
    return AlertDialog(
      title: Text(tr('おまかせの結果', 'Auto Mode results')),
      content: SingleChildScrollView(
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
            Text(useTricks
                ? tr('$sportId ／ トリック特化モデル（前後各1秒）',
                    '$sportId / Trick model (1 s on each side)')
                : tr('競技モデル：$sportId', 'Sport model: $sportId')),
            Text(tr('${outcomes.length}本中 $added本に区間を追加しました。',
                'Added clips to $added of ${outcomes.length} videos.')),
            const SizedBox(height: 10),
            for (final outcome in outcomes)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(outcome.name,
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text('　${outcome.describe(useTricks: useTricks)}',
                          style: TextStyle(
                              color: outcome.status == OmakaseStatus.failed
                                  ? const Color(0xffa33a3a)
                                  : null)),
                    ]),
              ),
            const SizedBox(height: 6),
            Text(
                tr('保存はしていません。区間を確認してから「選択した区間を個別保存…」で保存してください。',
                    'Review the clips, then use “Save Selected Clips…” to export them.'),
                style: TextStyle(fontSize: 12, color: Colors.blueGrey)),
          ])),
      actions: [
        FilledButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('閉じる', 'Close'))),
      ],
    );
  }
}
