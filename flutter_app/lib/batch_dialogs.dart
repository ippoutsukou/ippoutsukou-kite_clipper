import 'package:flutter/material.dart';

import 'batch_plan.dart';
import 'batch_runner.dart';
import 'clip_session.dart';
import 'language.dart';

const _note = TextStyle(fontSize: 12, color: Colors.blueGrey);

/// 一括保存の確認。開始時は保存する計画を返し、キャンセルは null。
class BatchConfirmDialog extends StatefulWidget {
  const BatchConfirmDialog(
      {super.key, required this.items, this.android = false});
  final List<ClipItem> items;
  final bool android;
  @override
  State<BatchConfirmDialog> createState() => _BatchConfirmDialogState();
}

class _BatchConfirmDialogState extends State<BatchConfirmDialog> {
  bool includeSaved = false;

  @override
  Widget build(BuildContext context) {
    final plan = BatchPlan.from(widget.items, includeSaved: includeSaved);
    final hasSaved = BatchPlan.from(widget.items).skippedSaved > 0;
    final seconds = (plan.totalMs / 1000).toStringAsFixed(1);
    return AlertDialog(
      title: Text(tr('選択した区間を個別保存', 'Save Selected Clips')),
      content: SingleChildScrollView(
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
            Text(
                plan.isEmpty
                    ? tr('保存する区間がありません', 'No clips to save')
                    : tr(
                        '動画${plan.videoCount}本・区間${plan.entries.length}個（合計$seconds秒）',
                        'Videos: ${plan.videoCount} · Clips: ${plan.entries.length} ($seconds s total)'),
                style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            if (plan.unconfirmedVideos > 0)
              Text(tr('まだ開いていない動画${plan.unconfirmedVideos}本は、長さが未確認のため含まれません。',
                  'Unopened videos excluded because their duration is unknown: ${plan.unconfirmedVideos}.')),
            if (plan.noProposalVideos > 0)
              Text(tr(
                  'AIの提案がなかった動画${plan.noProposalVideos}本は含めません'
                      '（一覧の「︙」から全体を対象に戻せます）。',
                  'Videos excluded because AI found no clips: ${plan.noProposalVideos}'
                      '. Use ⋮ to include the entire video again.')),
            if (plan.uncheckedSegments > 0)
              Text(tr('区間の一覧でチェックを外した区間${plan.uncheckedSegments}個は含めません。',
                  'Unchecked clips excluded: ${plan.uncheckedSegments}.')),
            if (plan.wholeVideos > 0)
              Text(
                  tr(
                      '区間を決めていない動画${plan.wholeVideos}本は、全体'
                          '（合計${(plan.wholeMs / 1000).toStringAsFixed(1)}秒）がそのまま入ります。',
                      'Full videos included because no range was set: ${plan.wholeVideos}'
                          ' (${(plan.wholeMs / 1000).toStringAsFixed(1)} s total).'),
                  style: const TextStyle(color: Color(0xffa36a00))),
            if (plan.skippedSaved > 0)
              Text(tr('保存済みの区間${plan.skippedSaved}個はスキップします。',
                  'Previously saved clips skipped: ${plan.skippedSaved}.')),
            if (hasSaved)
              CheckboxListTile(
                  value: includeSaved,
                  onChanged: (value) =>
                      setState(() => includeSaved = value ?? false),
                  title: Text(tr(
                      '保存済みの区間も保存し直す', 'Save previously exported clips again')),
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                  dense: true),
            if (plan.isEmpty)
              Text(
                  hasSaved
                      ? tr('すべて保存済みです。保存し直す場合はチェックを入れてください。',
                          'All clips have been saved. Check the box to save them again.')
                      : tr('動画を一覧から選んで開くと、区間ができます。',
                          'Open a video from the list to create a clip.'),
                  style: const TextStyle(color: Color(0xffa33a3a))),
            const SizedBox(height: 8),
            Text(
                tr('選んだフォルダの中に「kite_clips_日時」フォルダを作り、「001_動画名_区間1.mp4」の形で保存します。既存のファイルは上書きしません。',
                    'Clips are saved as 001_video_clip1.mp4 in a new timestamped kite_clips folder. Existing files are preserved.'),
                style: _note),
            if (widget.android) ...[
              const SizedBox(height: 6),
              Text(
                  tr('保存中は画面を消灯させません。アプリを閉じたり別のアプリに切り替えたりすると、中断される場合があります。',
                      'The screen stays on during export. Closing the app or switching apps may interrupt it.'),
                  style: _note),
            ],
          ])),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('キャンセル', 'Cancel'))),
        FilledButton(
            onPressed: plan.isEmpty ? null : () => Navigator.pop(context, plan),
            child: Text(tr('保存先を選ぶ…', 'Choose Destination…'))),
      ],
    );
  }
}

/// 一括保存の結果。失敗は動画名・区間・理由を並べる。
class BatchResultDialog extends StatelessWidget {
  const BatchResultDialog(
      {super.key, required this.summary, required this.folderLabel});
  final BatchSummary summary;
  final String folderLabel;

  String get title {
    if (summary.abortReason != null || summary.cancelled)
      return tr('一括保存を中止しました', 'Export stopped');
    if (summary.failed > 0)
      return tr('一部を保存できませんでした', 'Some clips could not be saved');
    return tr('すべて保存しました', 'All clips saved');
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
              Text(
                  tr('成功${summary.saved}件・失敗${summary.failed}件・スキップ${summary.skippedSaved}件・未実行${summary.notRun}件',
                      'Saved: ${summary.saved} · Failed: ${summary.failed} · Skipped: ${summary.skippedSaved} · Pending: ${summary.notRun}'),
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              SelectableText(
                  tr('保存先：$folderLabel', 'Destination: $folderLabel')),
              if (summary.abortReason != null) ...[
                const SizedBox(height: 8),
                Text(tr('中止の理由：${summary.abortReason}',
                    'Stopped: ${summary.abortReason}')),
              ],
              if (summary.cancelled) ...[
                const SizedBox(height: 8),
                Text(tr('中止の指示により、残りは保存していません。',
                    'Remaining clips were skipped when export stopped.')),
              ],
              for (final failure in summary.failures) ...[
                const SizedBox(height: 8),
                SelectableText(tr(
                    '${failure.entry.item.name} 区間${failure.entry.segmentNumber}：${failure.error}',
                    '${failure.entry.item.name} clip ${failure.entry.segmentNumber}: ${failure.error}')),
              ],
              if (summary.failed > 0) ...[
                const SizedBox(height: 8),
                Text(
                    tr('失敗した保存先に未完成のファイルが残る場合があります。自動では削除しません。',
                        'Incomplete files may remain at the destination.'),
                    style: _note),
              ],
            ])),
        actions: [
          FilledButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('閉じる', 'Close'))),
        ],
      );
}
