import 'dart:typed_data';
import 'package:flutter/foundation.dart' show listEquals, setEquals;
import 'package:flutter/material.dart';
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
    return Column(mainAxisSize: MainAxisSize.min, children: [
      if (!compact)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: List.generate(
                  5,
                  (i) => Text('${(durationMs * i / 4000).toStringAsFixed(1)}秒',
                      style: const TextStyle(
                          fontSize: 10, color: Color(0xff738198))))),
        ),
      SizedBox(
          height: compact ? 48 : 64,
          child: Stack(fit: StackFit.expand, children: [
            TimelineFrames(frames: frames),
            IgnorePointer(
                child: CustomPaint(
                    painter: RangeShade(
                        start: safe.start / maximum,
                        end: safe.end / maximum,
                        others: bands,
                        otherMarks: otherMarks,
                        marks: marks))),
            SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  activeTrackColor: Colors.transparent,
                  inactiveTrackColor: Colors.transparent,
                  disabledActiveTrackColor: Colors.transparent,
                  disabledInactiveTrackColor: Colors.transparent,
                  trackHeight: 2,
                  rangeThumbShape:
                      const RoundRangeSliderThumbShape(enabledThumbRadius: 7),
                ),
                child: RangeSlider(
                    min: 0,
                    max: maximum,
                    values: safe,
                    labels: RangeLabels(
                        '${(safe.start / 1000).toStringAsFixed(3)}秒',
                        '${(safe.end / 1000).toStringAsFixed(3)}秒'),
                    onChanged: onChanged)),
          ])),
    ]);
  }
}

class RangeShade extends CustomPainter {
  const RangeShade(
      {required this.start,
      required this.end,
      this.others = const [],
      this.otherMarks = const [],
      this.marks = const {}});
  final double start, end;
  final List<Set<SegmentMark>> otherMarks;
  final Set<SegmentMark> marks;

  /// 他区間の0〜1の位置。暗幕の上に重ねて、選択外でも見えるようにする。
  final List<RangeValues> others;
  @override
  void paint(Canvas canvas, Size size) {
    final width = (size.width - 48).clamp(0.0, double.infinity);
    final left = 24 + width * start;
    final right = 24 + width * end;
    final top = 6.0;
    final bottom = size.height - 6;
    final shade = Paint()..color = const Color(0x990f2033);
    canvas.drawRect(Rect.fromLTRB(24, top, left, bottom), shade);
    canvas.drawRect(Rect.fromLTRB(right, top, size.width - 24, bottom), shade);
    final band = Paint()..color = const Color(0x55ffb020);
    final mark = Paint()..color = const Color(0xffffb020);
    // 印は帯の上端に色の線で出す（①赤・③青。両方なら2本）。
    void markLines(double l, double r, Set<SegmentMark> set) {
      var y = top;
      for (final m in SegmentMark.values) {
        if (!set.contains(m)) continue;
        canvas.drawRect(Rect.fromLTRB(l, y, r, y + 4), Paint()..color = m.color);
        y += 4;
      }
    }

    for (var i = 0; i < others.length; i++) {
      final other = others[i];
      final l = 24 + width * other.start;
      final r = 24 + width * other.end;
      canvas.drawRect(Rect.fromLTRB(l, top, r, bottom), band);
      canvas.drawRect(Rect.fromLTRB(l, bottom - 4, r, bottom), mark);
      if (i < otherMarks.length) markLines(l, r, otherMarks[i]);
    }
    markLines(left, right, marks);
    final border = Paint()
      ..color = const Color(0xff1266ff)
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    canvas.drawRect(Rect.fromLTRB(left, top, right, bottom), border);
    canvas.drawLine(Offset(left, 1), Offset(left, size.height - 1), border);
    canvas.drawLine(Offset(right, 1), Offset(right, size.height - 1), border);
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
      !listEquals(oldDelegate.otherMarks, otherMarks) ||
      !setEquals(oldDelegate.marks, marks);
}
