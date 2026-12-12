import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kite_clipper_flutter/ai_segments.dart';
import 'package:kite_clipper_flutter/analysis_service.dart';
import 'package:kite_clipper_flutter/clip_session.dart';
import 'package:kite_clipper_flutter/omakase.dart';
import 'package:kite_clipper_flutter/session_store.dart';

const model = SportModel(
  id: 'kite',
  displayName: 'kite',
  enter: 0.5,
  exit: 0.4,
  smoothWindow: 1,
  frameIntervalMs: 1000,
  preRollMs: 0,
  postRollMs: 0,
  intercept: 0,
  coefficients: [],
);

/// 1秒ごとの点数から解析結果を作る。
AnalysisResult result(List<double> scores,
        {int durationMs = 10000, bool cancelled = false}) =>
    AnalysisResult(
      durationMs: durationMs,
      timesMs: [for (var i = 0; i < scores.length; i++) i * 1000],
      scores: scores,
      modelMs: 0,
      extractMs: 0,
      inferMs: 0,
      totalMs: 0,
      truncated: false,
      cancelled: cancelled,
    );

OmakaseOutcome apply(ClipItem item, AnalysisResult r) => applyOmakaseResult(
    item: item, result: r, model: model, sportId: 'kite', intervalMs: 1000);

void main() {
  test('トリック設定を作業記録から復元し、旧形式では競技を使う', () {
    const settings = OmakaseSettings(
        enabled: true, sportId: 'kite_static', intervalMs: 2000, useTricks: true);
    final saved = decodeSession(encodeSession(ClipSession(), omakase: settings));
    expect(saved.omakase.toJson(), settings.toJson());
    final old = settings.toJson()..remove('useTricks');
    expect(OmakaseSettings.fromJson(old).useTricks, isFalse);
    expect(OmakaseSettings.fromJson(old).enabled, isTrue);
    expect(OmakaseSettings.fromJson({...settings.toJson(), 'sportId': 'wing'}).enabled, isFalse);
  });

  OmakaseOutcome autoTrick(ClipItem item, List<double>? tricks,
      {bool partial = false}) => applyOmakaseResult(
    item: item, sportId: 'kite', model: model, intervalMs: 1000,
    useTricks: true, trickThreshold: 0.6,
    result: AnalysisResult(
        durationMs: 10000, timesMs: const [0, 1000, 4000, 5000, 6000],
        scores: const [0.9, 0.9, 0, 0, 0],
        scoresByModel: {if (tricks != null) 'mark_trick': tricks},
        modelMs: 0, extractMs: 0, inferMs: 0, totalMs: 0,
        truncated: false, cancelled: partial));

  test('競技の候補とは別にトリックの前後1秒をまとめて自動追加し両方の点数を残す', () {
    final item = ClipItem('a.mp4');
    final outcome = autoTrick(item, [0, 0, 0.6, 0.7, 0.9]);
    expect(outcome.added, 1);
    expect([item.startMs, item.endMs], [3000, 7000]);
    expect(item.analysis!.scores.first, 0.9);
    expect(item.analysis!.markScores['mark_trick']!.first, 0);
    expect(item.segments.single.included, isTrue);
  });

  test('競技に候補があってもトリック0件は全編を除外し、中断と失敗は区別する', () {
    final item = ClipItem('b.mp4')..setDuration(10000);
    final low = List<double>.filled(5, 0.1);
    expect(autoTrick(item, null).status, OmakaseStatus.failed);
    expect(autoTrick(item, [0.9]).status, OmakaseStatus.failed);
    expect(item.analysis, isNull);
    expect(autoTrick(item, low, partial: true).partial, isTrue);
    expect(item.excludedNoProposals, isFalse);
    expect(autoTrick(item, low).status, OmakaseStatus.noProposals);
    expect(item.excludedNoProposals, isTrue);
    expect(item.isUntouchedDefault, isTrue);
  });

  group('設定', () {
    test('保存と読み込みで値が変わらない', () {
      const settings =
          OmakaseSettings(enabled: true, sportId: 'wing', intervalMs: 2000);
      final back = OmakaseSettings.fromJson(
          jsonDecode(jsonEncode(settings.toJson())));
      expect(back.enabled, isTrue);
      expect(back.sportId, 'wing');
      expect(back.intervalMs, 2000);
    });

    test('不正な記録はOFFに戻す', () {
      for (final raw in [
        null,
        'x',
        {'enabled': 'yes', 'sportId': 'kite', 'intervalMs': 1000},
        {'enabled': true, 'sportId': 'unknown', 'intervalMs': 1000},
        {'enabled': true, 'sportId': 'kite', 'intervalMs': 1500},
      ]) {
        expect(OmakaseSettings.fromJson(raw).enabled, isFalse, reason: '$raw');
      }
    });

    test('作業記録に残り、古い記録（設定なし）はOFFで読める', () {
      final session = ClipSession()..add(['a.mp4']);
      const settings =
          OmakaseSettings(enabled: true, sportId: 'kite_static', intervalMs: 1000);
      final restored = decodeSession(
          encodeSession(session, omakase: settings),
          exists: (_) => true);
      expect(restored.omakase.enabled, isTrue);
      expect(restored.omakase.sportId, 'kite_static');

      final old = jsonDecode(encodeSession(session)) as Map<String, dynamic>
        ..remove('omakase');
      final fromOld = decodeSession(jsonEncode(old), exists: (_) => true);
      expect(fromOld.omakase.enabled, isFalse);
      expect(fromOld.session.items, hasLength(1));
    });
  });

  group('解析結果の反映', () {
    test('まだ開いていない動画は長さを設定し、初期区間を提案で置き換える', () {
      final item = ClipItem('a.mp4');
      final outcome =
          apply(item, result([0.1, 0.9, 0.9, 0.1, 0.1, 0.8, 0.1]));
      expect(outcome.status, OmakaseStatus.added);
      expect(outcome.added, 2);
      expect(item.durationMs, 10000);
      expect(item.segments.map((s) => [s.startMs, s.endMs]).toList(), [
        [1000, 2000],
        [5000, 5100],
      ]);
      expect(item.analysis!.matches(
          sportId: 'kite', intervalMs: 1000, durationMs: 10000), isTrue);
    });

    test('提案0個なら区間は変えず、保存・まとめる対象から外す', () {
      final item = ClipItem('a.mp4')..setDuration(10000);
      final outcome = apply(item, result([0.1, 0.2, 0.3]));
      expect(outcome.status, OmakaseStatus.noProposals);
      expect(outcome.describe(), contains('対象から外しました'));
      expect(item.isUntouchedDefault, isTrue);
      expect(item.analysis, isNotNull);
      expect(item.excludedNoProposals, isTrue);
    });

    test('途中までの結果で提案0個なら外さない', () {
      final item = ClipItem('a.mp4')..setDuration(10000);
      final outcome = apply(item, result([0.1, 0.2], cancelled: true));
      expect(outcome.status, OmakaseStatus.noProposals);
      expect(item.excludedNoProposals, isFalse);
    });

    test('触った区間がある動画は、提案0個でも対象のまま', () {
      final item = ClipItem('a.mp4')..setDuration(10000);
      item.setRange(1000, 3000);
      apply(item, result([0.1, 0.2, 0.3]));
      expect(item.noProposals, isTrue);
      expect(item.excludedNoProposals, isFalse);
    });

    test('提案0個の後に区間を変えると対象に戻り、提案を入れると印が消える', () {
      final item = ClipItem('a.mp4')..setDuration(10000);
      apply(item, result([0.1, 0.2, 0.3]));
      item.setRange(0, 4000);
      expect(item.excludedNoProposals, isFalse);

      final other = ClipItem('b.mp4')..setDuration(10000);
      apply(other, result([0.1, 0.2, 0.3]));
      apply(other, result([0.9, 0.9, 0.1]));
      expect(other.noProposals, isFalse);
      expect(other.segments, hasLength(1));
      expect(other.segments.first.startMs, 0);
      expect(other.segments.first.endMs, 1000);
    });

    test('利用者が触った区間は残し、後ろに足す', () {
      final item = ClipItem('a.mp4')..setDuration(10000);
      item.setRange(3000, 4000);
      apply(item, result([0.9, 0.9, 0.1]));
      expect(item.segments.first.startMs, 3000);
      expect(item.segments, hasLength(2));
    });

    test('上限を超える分は追加せず、数を返す', () {
      final item = ClipItem('a.mp4')..setDuration(100000);
      item.setRange(0, 500);
      while (item.segments.length < ClipItem.maxSegments - 1) {
        item.addSegmentRange(0, 500);
      }
      final outcome = apply(
          item, result([0.9, 0.1, 0.9, 0.1, 0.9], durationMs: 100000));
      expect(outcome.added, 1);
      expect(outcome.overLimit, 2);
      expect(item.segments, hasLength(ClipItem.maxSegments));
    });

    test('中止した結果は途中までとして記録し、再利用の対象にしない', () {
      final item = ClipItem('a.mp4');
      final outcome = apply(item, result([0.9, 0.9], cancelled: true));
      expect(outcome.partial, isTrue);
      expect(outcome.describe(), contains('途中まで'));
      expect(item.analysis!.partial, isTrue);
    });
  });
}
