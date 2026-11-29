import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ai_segments.dart';
import 'clip_session.dart';

/// 区間に付ける場面の印。AIは区間を消さず、印を付けるだけ（HIGHLIGHT_MODELS_PLAN.md §2.1・§2.4）。
enum SegmentMark {
  trick('mark_trick', '①', '①トリック', Color(0xffdc2626), Color(0xfffdecec)),
  person('mark_person', '③', '③人物・笑顔', Color(0xff1266ff), Color(0xffe8f0ff));

  const SegmentMark(this.modelId, this.short, this.label, this.color, this.tint);

  /// assets/models/<modelId>.json（owner_eval/mark_models.py で書き出す）。
  final String modelId;
  final String short;
  final String label;
  final Color color;
  final Color tint;
}

/// 印のモデルは kite の素材で学習したので、カイトの競技だけで使う。
const markSportIds = {'kite', 'kite_static'};

bool marksSupported(String sportId) => markSportIds.contains(sportId);

/// 印のモデル。しきい値は JSON の mark_threshold（なければ enter）。
class MarkModel {
  const MarkModel(this.mark, this.model, this.threshold);
  final SegmentMark mark;
  final SportModel model;
  final double threshold;
}

Future<List<MarkModel>>? _loaded;

/// 印のモデルを読み込む（一度だけ）。読めなければ空（印なしで今までどおり動く）。
Future<List<MarkModel>> loadMarkModels() => _loaded ??= () async {
      final models = <MarkModel>[];
      for (final mark in SegmentMark.values) {
        try {
          final text =
              await rootBundle.loadString('assets/models/${mark.modelId}.json');
          final model = SportModel.fromJson(text);
          models.add(MarkModel(mark, model, markThreshold(text, model)));
        } catch (_) {
          // 印のモデルがなくても区間の提案は動かす。
        }
      }
      return models;
    }();

double markThreshold(String json, SportModel model) {
  final match = RegExp(r'"mark_threshold"\s*:\s*([0-9.]+)').firstMatch(json);
  return match == null ? model.enter : double.parse(match[1]!);
}

/// 解析結果のモデルごとの点数から、印のモデルの分だけを取り出す（AnalysisRecord に残す）。
Map<String, List<double>> pickMarkScores(Map<String, List<double>> byModel) => {
      for (final mark in SegmentMark.values)
        if (byModel[mark.modelId] != null) mark.modelId: byModel[mark.modelId]!
    };

/// 区間の中の採点したコマで、点数がしきい値以上のものがあれば印を付ける。
/// 範囲を直すと、その範囲で付け直す（記録に残すのは点数だけ）。
Set<SegmentMark> segmentMarks(AnalysisRecord? analysis, int startMs, int endMs,
    Map<SegmentMark, double> thresholds) {
  if (analysis == null || analysis.markScores.isEmpty) return const {};
  final marks = <SegmentMark>{};
  for (final mark in SegmentMark.values) {
    final scores = analysis.markScores[mark.modelId];
    final threshold = thresholds[mark];
    if (scores == null || threshold == null) continue;
    for (var i = 0; i < analysis.timesMs.length && i < scores.length; i++) {
      final t = analysis.timesMs[i];
      if (t < startMs || t > endMs) continue;
      if (scores[i] >= threshold) {
        marks.add(mark);
        break;
      }
    }
  }
  return marks;
}

/// 印の小さな札（①・③）。区間チップ・区間の一覧・目次で使う。
class MarkBadge extends StatelessWidget {
  const MarkBadge(this.mark, {super.key, this.long = false});
  final SegmentMark mark;
  final bool long;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
        decoration: BoxDecoration(
            color: mark.tint,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: mark.color.withValues(alpha: 0.5))),
        child: Text(long ? mark.label : mark.short,
            style: TextStyle(
                fontSize: 11, fontWeight: FontWeight.w700, color: mark.color)),
      );
}

/// 印なしの札（区間の一覧で使う）。
class NoMarkBadge extends StatelessWidget {
  const NoMarkBadge({super.key});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
        decoration: BoxDecoration(
            color: const Color(0xfff1f3f5),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: const Color(0xffcfd6de))),
        child: const Text('印なし',
            style: TextStyle(fontSize: 11, color: Color(0xff64707c))),
      );
}
