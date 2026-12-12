import 'package:flutter/material.dart';
import 'language.dart';
import 'marks.dart';
import 'range_timeline.dart';

Future<void> showGuide(BuildContext context, {bool help = false}) =>
    showDialog<void>(
      context: context,
      builder: (_) => GuideDialog(help: help),
    );

class GuideDialog extends StatefulWidget {
  const GuideDialog({super.key, required this.help});
  final bool help;

  @override
  State<GuideDialog> createState() => _GuideDialogState();
}

class _GuideDialogState extends State<GuideDialog> {
  late int page = widget.help ? -1 : 0;

  @override
  Widget build(BuildContext context) {
    final steps = [
      (
        tr('動画を追加する', 'Add videos'),
        tr('「動画を追加…」を押し、編集したい動画を選びます。複数の動画をまとめて選べます。\n\nまずは短い動画を1本選び、プレビューを確認しましょう。元動画は変更されません。',
            'Choose Add Videos… and select one or more videos.\n\nTry a short video first and check the preview. Your originals stay intact.')
      ),
      (
        tr('AI解析と採用区間の選択', 'Analyze and select clips'),
        tr('「AI解析」で競技を選びます。kite・kite_staticでは「区間の決め方」で「トリック」を選ぶと、技の前後に各1秒を加えた区間を作れます。フレーム間隔を選んで「解析する」を押し、時刻を確認して「区間として追加」を押します。\n\n「区間の一覧…」では、最初は全区間にチェックが入っています。不要な区間のチェックを外すと、個別保存と結合の対象から外れます。区間名に取り消し線が付き、チェックを戻すと再び採用できます。\n\n上端の赤線は①トリック、紫線は③人物・笑顔の候補です。AIが区間内で検出すると、線がその区間全体に付きます。',
            'Open AI Analysis, then choose a sport. For kite or kite_static, select Tricks under Find clips by to include 1 second before and after each trick. Choose a frame interval and select Analyze. Review the times and choose Add Suggested Clips.\n\nAll clips start checked in Clip List… Uncheck any you want to exclude from separate and merged exports. Excluded clips have a line through their names. Check them again to include them.\n\nA red line at the top marks a possible trick (①). Purple marks a person or smile (③). Each line spans the whole clip containing the detection.')
      ),
      (
        tr('開始・終了を微調整する', 'Fine-tune the range'),
        tr('「区間の一覧…」で行を押すと、編集中の区間が青枠になります。左右の丸いつまみで範囲を変えます。ジャンプの踏み切りや着地が切れるときは、前後を少し広げます。\n\n「開始」「終了」の時刻を押して直接入力し、「適用」でも調整できます。再生して範囲を確認しましょう。',
            'Open a row in Clip List… and drag the handles at each end. Extend the range to keep the takeoff and landing.\n\nFor precise edits, select Start or End, enter a time and choose Apply. Play the clip to check it.')
      ),
      (
        tr('採用区間を個別に保存する', 'Save separate clips'),
        tr('「$individualLabel」で、チェックした区間を1つずつ別の動画に保存します。保存済みの区間は、保存し直す設定を選ぶと再出力できます。\n\nいま開いている範囲だけなら「この区間を保存」を押します。区間未設定の動画が全編入る場合は、保存前の確認画面に表示されます。',
            'Use “$individualLabel” to export each checked clip as a separate video. Check the re-export option to include previously saved clips.\n\nSave This Clip exports the current range alone. Check the confirmation for any full-length videos without a trimmed range.')
      ),
      (
        tr('選んだ区間を1本に結合する', 'Merge clips into one video'),
        tr('2区間以上にチェックを入れ、「$mergeLabel」を押します。順番を確認して保存先を選びます。個別保存は不要です。\n\n動画の順番は一覧の「︙」から「上へ」「下へ」で変えられます。撮影形式が違う場合は、結合できるか確認画面で確かめてください。',
            'Check at least two clips and choose “$mergeLabel”. Review the order and choose a destination. You can merge directly without exporting separate clips.\n\nUse ⋮ → Move Up or Move Down to reorder videos. Check the confirmation for format compatibility.')
      ),
    ];
    final menu = page < 0;
    void go(int index) => setState(() => page = index);
    void close() => Navigator.pop(context);
    return Dialog(
      insetPadding: const EdgeInsets.all(12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 510),
        child: SingleChildScrollView(
          key: ValueKey(page),
          padding: const EdgeInsets.all(20),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(children: [
                  if (!menu && widget.help)
                    IconButton(
                        onPressed: () => go(-1),
                        icon: const Icon(Icons.list),
                        tooltip: helpLabel),
                  Expanded(
                      child: Text(menu ? helpLabel : guideLabel,
                          style: Theme.of(context).textTheme.titleMedium)),
                  if (!menu) Text('${page + 1} / ${steps.length}'),
                  IconButton(
                      onPressed: close,
                      tooltip: tr('閉じる', 'Close'),
                      icon: const Icon(Icons.close)),
                ]),
                if (menu) ...[
                  FilledButton(onPressed: () => go(0), child: Text(guideLabel)),
                  for (var i = 0; i < steps.length; i++)
                    ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(steps[i].$1),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => go(i)),
                  ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: Text(tr('おまかせモードとは', 'Auto Mode')),
                      children: [
                        Text(tr(
                            '画面上部の星を押します。kite・kite_staticでは「区間の決め方」で「トリック」を選べます。「ONにする」を押してから動画を追加すると、技の前後に各1秒を加えた区間を自動で作ります。検出0件の動画は全編を個別保存・結合に含めません。保存は手動です。追加済みの動画には「AI解析」を使います。設定を変えるには星を押してOFFにし、もう一度押します。',
                            'Tap the sparkle icon. For kite or kite_static, choose Tricks to include one second on each side of each trick. Enable Auto Mode before adding videos. Videos with no detections are excluded from batch export and merging. Review and save manually. Use AI Analysis for existing videos. To change settings, turn Auto Mode off and tap again.'))
                      ]),
                  ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: Text(tr('よくある質問', 'FAQ')),
                      children: [
                        Text(tr(
                            '候補が出ないときは？\n競技を確認し、再解析してください。提案が0件で対象外になった動画は、一覧の「︙」→「全体を対象に戻す」で戻せます。\n\n保存した範囲が少しずれるのは？\n高速コピーでは切り出す位置が前後することがあります。保存後に再生して確認してください。',
                            'No suggestions?\nCheck your sport and analyze again. For excluded videos, choose ⋮ → Include Entire Video.\n\nWhy does timing vary?\nFast copy may shift clip boundaries. Play the saved file to verify it.'))
                      ]),
                ] else ...[
                  _Diagram(page),
                  const SizedBox(height: 16),
                  Text(steps[page].$1,
                      style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 12),
                  Text(steps[page].$2, style: const TextStyle(height: 1.55)),
                  const SizedBox(height: 20),
                  Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      spacing: 8,
                      children: [
                        TextButton(
                            onPressed: page == 0 ? close : () => go(page - 1),
                            child: Text(page == 0
                                ? tr('スキップ', 'Skip')
                                : tr('戻る', 'Back'))),
                        FilledButton(
                            onPressed: page == steps.length - 1
                                ? close
                                : () => go(page + 1),
                            child: Text(page == steps.length - 1
                                ? tr('さっそく使ってみる', 'Get Started')
                                : tr('次へ', 'Next'))),
                      ]),
                ],
              ]),
        ),
      ),
    );
  }
}

class _Diagram extends StatelessWidget {
  const _Diagram(this.page);
  final int page;

  @override
  Widget build(BuildContext context) {
    Widget example(int start, int end) => IgnorePointer(
          child: RangeTimeline(
            frames: List.filled(8, null),
            values: RangeValues(start.toDouble(), end.toDouble()),
            durationMs: 30000,
            compact: true,
            onChanged: null,
            others: const [RangeValues(1000, 7000), RangeValues(9000, 15000)],
            otherIncluded: const [true, false],
            otherMarks: const [
              {SegmentMark.person},
              {}
            ],
            marks: const {SegmentMark.trick},
          ),
        );

    Widget clip(int number) => Expanded(
            child: Column(children: [
          Icon(number == 2 ? Icons.check_box_outline_blank : Icons.check_box,
              size: 18),
          Text(tr('区間$number', 'Clip $number'),
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 12,
                  decoration: number == 2
                      ? TextDecoration.lineThrough
                      : TextDecoration.none)),
        ]));

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
      decoration: BoxDecoration(
          color: const Color(0xffedf5ff),
          borderRadius: BorderRadius.circular(14)),
      child: IconTheme(
        data: const IconThemeData(color: timelineBlue),
        child: Column(children: [
          if (page == 0) ...[
            const Icon(Icons.video_library_outlined, size: 44),
            Text(tr('＋ 動画を追加…', '＋ Add Videos…')),
          ] else ...[
            if (page == 2) ...[
              const Text('00:20 – 00:26'),
              example(20000, 26000),
              const Icon(Icons.arrow_downward),
              const Text('00:18 – 00:28'),
            ],
            example(18000, 28000),
            Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(children: [clip(1), clip(2), clip(3)])),
            const SizedBox(height: 8),
            if (page <= 2) ...[
              const TimelineLegend(),
              const SizedBox(height: 8),
              Text(
                  tr('例：青枠の区間3を編集中です。画像の下のオレンジの実線は採用した区間1、グレーの破線は除外した区間2です。',
                      'The blue frame shows clip 3 being edited. Below the images, the solid orange line marks included clip 1 and the dashed gray line marks excluded clip 2.'),
                  style: const TextStyle(fontSize: 12)),
            ] else ...[
              const Icon(Icons.arrow_downward),
              Text(
                  page == 3
                      ? tr('区間1 → 動画1.mp4\n区間3 → 動画2.mp4',
                          'Clip 1 → Video 1.mp4\nClip 3 → Video 2.mp4')
                      : tr('区間1 ＋ 区間3 → 1本の動画', 'Clip 1 + Clip 3 → One video'),
                  textAlign: TextAlign.center),
            ],
          ],
        ]),
      ),
    );
  }
}
