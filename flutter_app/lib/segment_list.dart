import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'clip_session.dart';
import 'language.dart';
import 'marks.dart';
import 'timeline_frames.dart';

/// 区間の一覧の1行（1区間）。番号は画面の「動画N」「区間N」と同じ1始まり。
class SegmentRow {
  const SegmentRow(
      {required this.item,
      required this.segment,
      required this.listNumber,
      required this.segmentNumber,
      required this.marks});
  final ClipItem item;
  final ClipSegment segment;
  final int listNumber;
  final int segmentNumber;
  final Set<SegmentMark> marks;
  int get lengthMs => segment.endMs - segment.startMs;
}

/// 絞り込み。見え方だけで、チェック（まとめる対象か）は変えない。
enum SegmentFilter {
  all,
  trick,
  person,
  none;

  String get label => switch (this) {
        all => tr('すべて', 'All'),
        trick => SegmentMark.trick.label,
        person => SegmentMark.person.label,
        none => tr('印なし', 'Unmarked'),
      };

  bool accepts(SegmentRow row) => switch (this) {
        SegmentFilter.all => true,
        SegmentFilter.trick => row.marks.contains(SegmentMark.trick),
        SegmentFilter.person => row.marks.contains(SegmentMark.person),
        SegmentFilter.none => row.marks.isEmpty,
      };
}

/// 一覧の順・区間番号の順に全区間を並べる。長さ未確認の動画と、提案0個で対象外の動画は出さない。
List<SegmentRow> buildSegmentRows(List<ClipItem> items,
    Set<SegmentMark> Function(ClipItem item, ClipSegment segment) marksOf) {
  final rows = <SegmentRow>[];
  for (var i = 0; i < items.length; i++) {
    final item = items[i];
    if (item.segments.isEmpty || item.excludedNoProposals) continue;
    for (var n = 0; n < item.segments.length; n++) {
      final segment = item.segments[n];
      rows.add(SegmentRow(
          item: item,
          segment: segment,
          listNumber: i + 1,
          segmentNumber: n + 1,
          marks: marksOf(item, segment)));
    }
  }
  return rows;
}

/// 区間の一覧を閉じたときの依頼。
sealed class SegmentListResult {
  const SegmentListResult();
}

/// この区間を編集画面で開く。
class OpenSegment extends SegmentListResult {
  const OpenSegment(this.item, this.index);
  final ClipItem item;
  final int index;
}

/// チェックした区間を1本にまとめる。
class MergeChecked extends SegmentListResult {
  const MergeChecked();
}

String _seconds(int ms) => (ms / 1000).toStringAsFixed(1);

String formatLength(int ms) {
  final s = (ms / 1000).round();
  return tr('${s ~/ 60}分${(s % 60).toString().padLeft(2, '0')}秒',
      '${s ~/ 60}m ${(s % 60).toString().padLeft(2, '0')}s');
}

/// サムネイル（区間の中ほどのコマ）。開き直しても作り直さないよう覚えておく。
final Map<String, Uint8List?> _thumbCache = {};

/// 全動画の区間を1画面に並べ、印で絞り込み、まとめる対象をチェックで選ぶ（§2.4 A）。
class SegmentListPage extends StatefulWidget {
  const SegmentListPage(
      {super.key,
      required this.items,
      required this.marksOf,
      required this.onChanged,
      required this.canMerge,
      this.initialOffset = 0,
      this.onOffset,
      this.extract = extractTimelineFrame});
  final List<ClipItem> items;
  final Set<SegmentMark> Function(ClipItem item, ClipSegment segment) marksOf;

  /// チェックを変えたとき（作業記録の保存に使う）。
  final VoidCallback onChanged;

  /// この環境で1本にまとめられるか。
  final bool canMerge;
  final double initialOffset;
  final ValueChanged<double>? onOffset;
  final Future<Uint8List?> Function(String source, int positionMs) extract;

  @override
  State<SegmentListPage> createState() => _SegmentListPageState();
}

class _SegmentListPageState extends State<SegmentListPage> {
  late final List<SegmentRow> rows =
      buildSegmentRows(widget.items, widget.marksOf);
  late final ScrollController scroll =
      ScrollController(initialScrollOffset: widget.initialOffset);
  SegmentFilter filter = SegmentFilter.all;
  // サムネイルは1枚ずつ順に取り出す（同時に何本も FFmpeg を動かさない）。
  Future<void> queue = Future.value();
  final requested = <String>{};
  bool disposed = false;

  @override
  void dispose() {
    disposed = true;
    widget.onOffset
        ?.call(scroll.hasClients ? scroll.offset : widget.initialOffset);
    scroll.dispose();
    super.dispose();
  }

  String thumbKey(SegmentRow row) =>
      '${row.item.path}|${(row.segment.startMs + row.segment.endMs) ~/ 2}';

  void requestThumb(SegmentRow row) {
    final key = thumbKey(row);
    if (_thumbCache.containsKey(key) || !requested.add(key)) return;
    final position = (row.segment.startMs + row.segment.endMs) ~/ 2;
    queue = queue.then((_) async {
      if (disposed) return;
      Uint8List? bytes;
      try {
        bytes = await widget.extract(row.item.path, position);
      } catch (_) {/* 空欄のまま */}
      _thumbCache[key] =
          bytes != null && bytes.isNotEmpty && bytes.length <= 512 * 1024
              ? bytes
              : null;
      if (!disposed && mounted) setState(() {});
    });
  }

  void setIncluded(Iterable<SegmentRow> targets, bool value) {
    setState(() {
      for (final row in targets) {
        row.segment.included = value;
      }
    });
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final shown = rows.where(filter.accepts).toList();
    final checked = rows.where((r) => r.segment.included).toList();
    final checkedMs = checked.fold<int>(0, (sum, r) => sum + r.lengthMs);
    final videos = rows.map((r) => r.item).toSet().length;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        title: Text(tr('区間の一覧', 'Clip List'),
            style: TextStyle(
                fontWeight: FontWeight.w700, color: Color(0xff14213d))),
      ),
      body: CustomScrollView(controller: scroll, slivers: [
        SliverToBoxAdapter(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Text(
                    tr('動画$videos本・区間${rows.length}個　チェックした区間${checked.length}個・合計 ${formatLength(checkedMs)}',
                        'Videos: $videos · Clips: ${rows.length} · Selected: ${checked.length} (${formatLength(checkedMs)})'),
                    style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                child: Text(
                    tr(
                        'チェックを外した区間は、個別保存・結合に入りません（区間は消えません）。'
                            '行を押すと、その区間を編集画面で開きます。',
                        'Unchecked clips are kept but excluded from individual and merged exports. '
                            'Select a row to edit the clip.'),
                    style: TextStyle(fontSize: 12, color: Color(0xff64707c))),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Wrap(spacing: 6, runSpacing: 4, children: [
                  for (final f in SegmentFilter.values)
                    ChoiceChip(
                        label:
                            Text('${f.label} ${rows.where(f.accepts).length}'),
                        selected: filter == f,
                        showCheckmark: false,
                        onSelected: (_) => setState(() => filter = f)),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                child: Wrap(spacing: 10, runSpacing: 6, children: [
                  FilledButton.icon(
                      icon: const Icon(Icons.check_box_outlined, size: 20),
                      onPressed:
                          shown.isEmpty ? null : () => setIncluded(shown, true),
                      label: Text(tr('表示中の${shown.length}個をチェック',
                          'Select visible (${shown.length})'))),
                  OutlinedButton.icon(
                      icon: const Icon(Icons.check_box_outline_blank, size: 20),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: Colors.white,
                        side: BorderSide(
                          color: shown.isEmpty
                              ? Theme.of(context).disabledColor
                              : Theme.of(context).colorScheme.primary,
                        ),
                      ),
                      onPressed: shown.isEmpty
                          ? null
                          : () => setIncluded(shown, false),
                      label: Text(tr('表示中の${shown.length}個のチェックを外す',
                          'Deselect visible (${shown.length})'))),
                ]),
              ),
              const Divider(height: 1),
            ])),
        shown.isEmpty
            ? SliverToBoxAdapter(
                child: Center(
                    child: Text(
                        tr('この絞り込みに当てはまる区間はありません。', 'No matching clips.'))))
            : SliverList.separated(
                itemCount: shown.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final row = shown[index];
                  requestThumb(row);
                  return _SegmentTile(
                      row: row,
                      thumbnail: _thumbCache[thumbKey(row)],
                      onChecked: (value) => setIncluded([row], value),
                      onOpen: () => Navigator.pop(context,
                          OpenSegment(row.item, row.segmentNumber - 1)));
                }),
      ]),
      bottomNavigationBar: Container(
        color: Colors.white,
        padding: const EdgeInsets.all(12),
        child: SafeArea(
          top: false,
          child: Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                    widget.canMerge
                        ? (checked.length < 2
                            ? tr('まとめるには2個以上チェックしてください',
                                'Select at least two clips to merge')
                            : '')
                        : tr('この環境ではまだ1本にまとめられません',
                            'Merging is unavailable on this device'),
                    style: const TextStyle(
                        fontSize: 12, color: Color(0xff64707c))),
                TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(tr('閉じる', 'Close'))),
                const SizedBox(width: 8),
                FilledButton.icon(
                    onPressed: widget.canMerge && checked.length >= 2
                        ? () => Navigator.pop(context, const MergeChecked())
                        : null,
                    icon: const Icon(Icons.merge_outlined, size: 18),
                    label: Text(tr('チェックした${checked.length}個を1本にまとめる…',
                        'Merge ${checked.length} Selected Clips…'))),
              ]),
        ),
      ),
    );
  }
}

class _SegmentTile extends StatelessWidget {
  const _SegmentTile(
      {required this.row,
      required this.thumbnail,
      required this.onChecked,
      required this.onOpen});
  final SegmentRow row;
  final Uint8List? thumbnail;
  final ValueChanged<bool> onChecked;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final included = row.segment.included;
    final muted = const Color(0xff8a94a0);
    return InkWell(
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(children: [
          Checkbox(
              value: included,
              onChanged: (value) => onChecked(value ?? true),
              semanticLabel: tr(
                  '動画${row.listNumber} 区間${row.segmentNumber}をまとめる対象にする',
                  'Include video ${row.listNumber} clip ${row.segmentNumber}')),
          Container(
            width: 96,
            height: 54,
            decoration: BoxDecoration(
                color: const Color(0xffe9edf2),
                borderRadius: BorderRadius.circular(4)),
            clipBehavior: Clip.antiAlias,
            child: thumbnail == null
                ? const Icon(Icons.movie_outlined, color: Color(0xffa0aab4))
                : Opacity(
                    opacity: included ? 1 : 0.45,
                    child: Image.memory(thumbnail!,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                        errorBuilder: (_, __, ___) => const Icon(
                            Icons.movie_outlined,
                            color: Color(0xffa0aab4)))),
          ),
          const SizedBox(width: 12),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                  tr('${row.listNumber}. ${row.item.name}　区間${row.segmentNumber}',
                      '${row.listNumber}. ${row.item.name} · Clip ${row.segmentNumber}'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: included ? null : muted)),
              const SizedBox(height: 4),
              Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (row.marks.isEmpty) const NoMarkBadge(),
                    for (final mark in SegmentMark.values)
                      if (row.marks.contains(mark)) MarkBadge(mark, long: true),
                    Text(
                        tr('${_seconds(row.segment.startMs)}〜${_seconds(row.segment.endMs)}秒',
                            '${_seconds(row.segment.startMs)}–${_seconds(row.segment.endMs)} s'),
                        style: TextStyle(fontSize: 12, color: muted)),
                  ]),
            ]),
          ),
          const SizedBox(width: 8),
          Text(tr('${_seconds(row.lengthMs)}秒', '${_seconds(row.lengthMs)} s'),
              style: TextStyle(color: included ? null : muted)),
          const Icon(Icons.chevron_right, color: Color(0xffa0aab4)),
        ]),
      ),
    );
  }
}
