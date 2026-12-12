import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show listEquals, setEquals;
import 'package:flutter/material.dart';
import 'language.dart';
import 'marks.dart';
import 'timeline_frames.dart';

/// 画像と暗幕・境界線を同じ24pxのトラック余白に合わせる。
class RangeTimeline extends StatelessWidget {
  const RangeTimeline(
      {super.key,
      required this.frames,
      required this.values,
      required this.durationMs,
      required this.onChanged,
      this.others = const [],
      this.otherIncluded = const [],
      this.otherMarks = const [],
      this.marks = const {},
      this.compact = false});
  final List<Uint8List?> frames;
  final RangeValues values;
  final int durationMs;
  final ValueChanged<RangeValues>? onChanged;

  /// 選択していない区間（ミリ秒）。表示のみで操作はできない。
  final List<RangeValues> others;

  /// [others] と同じ並びの印、選択中の区間の印。帯の上に色の線で出す。
  final List<Set<SegmentMark>> otherMarks;
  final List<bool> otherIncluded;
  final Set<SegmentMark> marks;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final maximum = durationMs > 0 ? durationMs.toDouble() : 1.0;
    final safe = RangeValues(
        values.start.clamp(0, maximum), values.end.clamp(0, maximum));
    final bands = others
        .map((o) => RangeValues(o.start.clamp(0, maximum) / maximum,
            o.end.clamp(0, maximum) / maximum))
        .toList();
    final extra = others.isEmpty ? 0.0 : _markerSpace;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      if (!compact)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: List.generate(
                  5,
                  (i) => Flexible(
                      child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                              tr('${(durationMs * i / 4000).toStringAsFixed(1)}秒',
                                  '${(durationMs * i / 4000).toStringAsFixed(1)} s'),
                              style: const TextStyle(
                                  fontSize: 10, color: Color(0xff738198))))))),
        ),
      SizedBox(
          height: (compact ? 48 : 64) + extra,
          child: Stack(fit: StackFit.expand, children: [
            Padding(
                padding: EdgeInsets.only(bottom: extra),
                child: TimelineFrames(frames: frames)),
            IgnorePointer(
                child: CustomPaint(
                    painter: RangeShade(
                        start: safe.start / maximum,
                        end: safe.end / maximum,
                        others: bands,
                        otherIncluded: otherIncluded,
                        otherMarks: otherMarks,
                        marks: marks))),
            Padding(
                padding: EdgeInsets.only(bottom: extra),
                child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      thumbColor: timelineBlue,
                      disabledThumbColor: timelineBlue,
                      activeTrackColor: Colors.transparent,
                      inactiveTrackColor: Colors.transparent,
                      disabledActiveTrackColor: Colors.transparent,
                      disabledInactiveTrackColor: Colors.transparent,
                      trackHeight: 2,
                      rangeThumbShape: const RoundRangeSliderThumbShape(
                          enabledThumbRadius: 7),
                    ),
                    child: RangeSlider(
                        min: 0,
                        max: maximum,
                        values: safe,
                        labels: RangeLabels(
                            tr('${(safe.start / 1000).toStringAsFixed(3)}秒',
                                '${(safe.start / 1000).toStringAsFixed(3)} s'),
                            tr('${(safe.end / 1000).toStringAsFixed(3)}秒',
                                '${(safe.end / 1000).toStringAsFixed(3)} s')),
                        onChanged: onChanged))),
          ])),
    ]);
  }
}

class RangeShade extends CustomPainter {
  const RangeShade(
      {required this.start,
      required this.end,
      this.others = const [],
      this.otherIncluded = const [],
      this.otherMarks = const [],
      this.marks = const {}});
  final double start, end;
  final List<Set<SegmentMark>> otherMarks;
  final List<bool> otherIncluded;
  final Set<SegmentMark> marks;

  /// 他区間の位置（0〜1）。採用状態はサムネイルの下に描く。
  final List<RangeValues> others;
  @override
  void paint(Canvas canvas, Size size) {
    final width = (size.width - 48).clamp(0.0, double.infinity);
    final left = 24 + width * start;
    final right = 24 + width * end;
    final top = 6.0;
    final bottom = size.height - 6 - (others.isEmpty ? 0 : _markerSpace);
    final shade = Paint()..color = const Color(0x990f2033);
    canvas.drawRect(Rect.fromLTRB(24, top, left, bottom), shade);
    canvas.drawRect(Rect.fromLTRB(right, top, size.width - 24, bottom), shade);

    // 印は帯の上端に色の線で出す（①赤・③紫。両方なら2本）。
    void markLines(double l, double r, Set<SegmentMark> set) {
      var y = top;
      for (final m in SegmentMark.values) {
        if (!set.contains(m)) continue;
        canvas.drawRect(
            Rect.fromLTRB(l, y, r, y + 4), Paint()..color = m.color);
        y += 4;
      }
    }

    bool included(int i) => i >= otherIncluded.length || otherIncluded[i];
    // 採用・除外の範囲が重なるときだけ上下に分け、短い区間も識別できるようにする。
    final split = others.asMap().keys.any((i) =>
        included(i) &&
        others.asMap().keys.any((j) =>
            !included(j) &&
            others[i].start < others[j].end &&
            others[j].start < others[i].end));
    for (var i = 0; i < others.length; i++) {
      final l = 24 + width * others[i].start;
      final r = 24 + width * others[i].end;
      final y = bottom + (split ? (included(i) ? 3 : 9) : 5);
      paintRangeMarker(canvas, Rect.fromLTRB(l, y, r, y + 4), included(i));
      if (i < otherMarks.length) markLines(l, r, otherMarks[i]);
    }
    markLines(left, right, marks);
    final border = Paint()
      ..color = timelineBlue
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    canvas.drawRect(Rect.fromLTRB(left, top, right, bottom), border);
    canvas.drawLine(Offset(left, 1), Offset(left, bottom + 1), border);
    canvas.drawLine(Offset(right, 1), Offset(right, bottom + 1), border);
    final tick = Paint()
      ..color = const Color(0xff8e9bac)
      ..strokeWidth = 1;
    for (var i = 0; i <= 16; i++) {
      final x = 24 + width * i / 16;
      canvas.drawLine(Offset(x, 0), Offset(x, i % 4 == 0 ? 5 : 3), tick);
    }
  }

  @override
  bool shouldRepaint(covariant RangeShade oldDelegate) =>
      oldDelegate.start != start ||
      oldDelegate.end != end ||
      !listEquals(oldDelegate.others, others) ||
      !listEquals(oldDelegate.otherIncluded, otherIncluded) ||
      !listEquals(oldDelegate.otherMarks, otherMarks) ||
      !setEquals(oldDelegate.marks, marks);
}

const timelineBlue = Color(0xff1266ff);
const timelineOrange = Color(0xffffb020);

const _markerSpace = 10.0;
const timelineExcluded = Color(0xff475569);

/// 実画面・ガイド・凡例で線の太さと破線の間隔を共用する。
void paintRangeMarker(Canvas canvas, Rect rect, bool included) {
  if (rect.isEmpty) return;
  final paint = Paint()..color = included ? timelineOrange : timelineExcluded;
  if (included) {
    canvas.drawRect(rect, paint);
    return;
  }
  final dash = math.min(8.0, rect.width * 0.4);
  for (var x = rect.left; x < rect.right; x += dash * 1.5) {
    canvas.drawRect(
        Rect.fromLTRB(x, rect.top, math.min(x + dash, rect.right), rect.bottom),
        paint);
  }
}

class TimelineLegend extends StatelessWidget {
  const TimelineLegend({super.key});

  @override
  Widget build(BuildContext context) {
    Widget entry(Widget symbol, String text) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            symbol,
            const SizedBox(width: 5),
            Flexible(
                child: Text(text,
                    style: const TextStyle(
                        fontSize: 12, color: Color(0xff334155)))),
          ],
        );
    return Wrap(
        spacing: 14,
        runSpacing: 4,
        alignment: WrapAlignment.center,
        children: [
          entry(
              Container(
                  width: 18,
                  height: 12,
                  decoration: BoxDecoration(
                      border: Border.all(color: timelineBlue, width: 2))),
              tr('編集中', 'Editing')),
          for (final included in [true, false])
            entry(
                CustomPaint(
                    size: const Size(32, 4), painter: _MarkerKey(included)),
                included
                    ? tr('採用した他区間', 'Other included clips')
                    : tr('除外した他区間', 'Excluded clips')),
          for (final mark in SegmentMark.values)
            entry(
                Container(width: 18, height: 4, color: mark.color), mark.label),
        ]);
  }
}

class _MarkerKey extends CustomPainter {
  const _MarkerKey(this.included);
  final bool included;
  @override
  void paint(Canvas canvas, Size size) =>
      paintRangeMarker(canvas, Offset.zero & size, included);
  @override
  bool shouldRepaint(_MarkerKey oldDelegate) =>
      included != oldDelegate.included;
}
