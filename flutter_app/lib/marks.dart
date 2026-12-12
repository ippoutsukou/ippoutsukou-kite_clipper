import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ai_segments.dart';
import 'analysis_service.dart';
import 'clip_session.dart';
import 'language.dart';

/// 区間に付ける場面の印。手動解析ではトリックの点数から区間も作れる。
enum SegmentMark {
  trick('mark_trick', '①', '①トリック', Color(0xffdc2626), Color(0xfffdecec)),
  person('mark_person', '③', '③人物・笑顔', Color(0xff9333ea), Color(0xfff3e8ff));

  const SegmentMark(
      this.modelId, this.short, this._label, this.color, this.tint);

  /// assets/models/<modelId>.json（owner_eval/mark_models.py で書き出す）。
  final String modelId;
  final String short;
  final String _label;
  String get label =>
      tr(_label, this == trick ? '① Trick' : '③ Person / smile');
  final Color color;
  final Color tint;
}

/// 印のモデルは kite の素材で学習したので、カイトの競技だけで使う。
const markSportIds = {'kite', 'kite_static'};

bool marksSupported(String sportId) => markSportIds.contains(sportId);

/// 手動とおまかせ共通。点数の欠落は検出0件と区別する。
List<ProposedSegment>? proposalsFromAnalysis({
  required AnalysisResult result,
  required SportModel sport,
  required int durationMs,
  required bool useTricks,
  required double? trickThreshold,
}) {
  if (!useTricks) {
    return buildProposedSegments(
        timesMs: result.timesMs,
        scores: result.scores,
        model: sport,
        durationMs: durationMs);
  }
  final scores = result.scoresByModel[SegmentMark.trick.modelId];
  if (!marksSupported(sport.id) || trickThreshold == null ||
      scores == null || scores.length != result.frames) {
    return null;
  }
  return buildTrickSegments(
      timesMs: result.timesMs,
      scores: scores,
      threshold: trickThreshold,
      durationMs: durationMs);
}

/// 赤い①と同じ基準で検出し、前後1秒が重なるか接する候補をまとめる。
List<ProposedSegment> buildTrickSegments({
  required List<int> timesMs,
  required List<double> scores,
  required double threshold,
  required int durationMs,
}) {
  if (timesMs.length != scores.length) {
    throw ArgumentError(tr('トリックの点数が不足しています', 'Missing trick scores'));
  }
  if (durationMs < ClipItem.minLengthMs) return [];
  final segments = <ProposedSegment>[];
  var start = 0, end = 0, hits = 0;
  var sum = 0.0;
  void finish() {
    if (hits > 0 && end - start >= ClipItem.minLengthMs) {
      segments.add(ProposedSegment(start, end, sum / hits));
    }
    hits = 0;
    sum = 0;
  }

  for (var i = 0; i < timesMs.length; i++) {
    final time = timesMs[i];
    if (time < 0 || time > durationMs || !(scores[i] >= threshold)) continue;
    final left = (time - 1000).clamp(0, durationMs);
    if (hits > 0 && left > end) finish();
    if (hits == 0) start = left;
    end = (time + 1000).clamp(0, durationMs);
    sum += scores[i];
    hits++;
  }
  finish();
  return segments;
}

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
        child: Text(tr('印なし', 'Unmarked'),
            style: TextStyle(fontSize: 11, color: Color(0xff64707c))),
      );
}
