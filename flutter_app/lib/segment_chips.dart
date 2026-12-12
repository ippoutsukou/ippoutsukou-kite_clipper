import 'package:flutter/material.dart';

import 'clip_session.dart';
import 'language.dart';
import 'marks.dart';

/// 区間の選択・追加・削除の依頼を通知するだけ。確認ダイアログと状態変更は呼び出し側。
class SegmentChips extends StatelessWidget {
  const SegmentChips(
      {super.key,
      required this.segments,
      required this.selected,
      required this.enabled,
      required this.onSelect,
      required this.onAdd,
      required this.onRemove,
      this.marks = const []});
  final List<ClipSegment> segments;
  final int selected;
  final bool enabled;
  final ValueChanged<int> onSelect;
  final VoidCallback onAdd;
  final ValueChanged<int> onRemove;

  /// 区間ごとの印（①③）。区間と同じ並び。足りない分は印なし。
  final List<Set<SegmentMark>> marks;

  @override
  Widget build(BuildContext context) {
    final full = segments.length >= ClipItem.maxSegments;
    return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (var i = 0; i < segments.length; i++) ...[
            ChoiceChip(
                label: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(tr('区間${i + 1}', 'Clip ${i + 1}'),
                      style: segments[i].included
                          ? null
                          : const TextStyle(
                              decoration: TextDecoration.lineThrough,
                              color: Color(0xff8a94a0))),
                  if (i < marks.length)
                    for (final mark in SegmentMark.values)
                      if (marks[i].contains(mark)) ...[
                        const SizedBox(width: 4),
                        MarkBadge(mark),
                      ],
                ]),
                tooltip: segments[i].included
                    ? null
                    : tr('区間の一覧でチェックを外した区間（保存・まとめるに入らない）',
                        'Unchecked in Clip List (excluded from export)'),
                avatar: segments[i].output == null
                    ? null
                    : const Icon(Icons.check_circle,
                        size: 16, color: Color(0xff147d55)),
                selected: i == selected,
                showCheckmark: false,
                onSelected: enabled ? (_) => onSelect(i) : null),
            if (i == selected)
              PopupMenuButton<String>(
                  tooltip: tr('区間${i + 1} の操作', 'Clip ${i + 1} actions'),
                  enabled: enabled,
                  icon: const Icon(Icons.more_vert, size: 18),
                  onSelected: (_) => onRemove(i),
                  itemBuilder: (_) => [
                        PopupMenuItem(
                            value: 'remove',
                            enabled: segments.length > 1,
                            child: Text(tr('この区間を削除', 'Remove Clip'))),
                      ]),
            const SizedBox(width: 6),
          ],
          ActionChip(
              avatar: const Icon(Icons.add, size: 16),
              label: Text(tr('区間を追加', 'Add Clip')),
              onPressed: enabled && !full ? onAdd : null),
          if (full)
            Padding(
                padding: EdgeInsets.only(left: 8),
                child: Text(
                    tr('1動画につき最大${ClipItem.maxSegments}区間です',
                        'Up to ${ClipItem.maxSegments} clips per video'),
                    style: TextStyle(fontSize: 12, color: Colors.blueGrey))),
        ]));
  }
}
