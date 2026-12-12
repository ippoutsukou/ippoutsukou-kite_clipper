import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite_clipper_flutter/analysis_dialogs.dart';
import 'package:kite_clipper_flutter/ai_segments.dart';
import 'package:kite_clipper_flutter/analysis_service.dart';
import 'package:kite_clipper_flutter/clip_session.dart';

ClipItem video({int durationMs = 60000}) =>
    ClipItem('a.mp4')..setDuration(durationMs);

List<ProposedSegment> proposals(int count) => [
      for (var i = 0; i < count; i++)
        ProposedSegment(i * 2000, i * 2000 + 1000, 0.8),
    ];

List<List<int>> ranges(ClipItem item) =>
    item.segments.map((s) => [s.startMs, s.endMs]).toList();

void main() {
  testWidgets('AI結果に表示したミリ秒の範囲で区間3を追加し選択する', (tester) async {
    final item = video(durationMs: 9824)
      ..setRange(2456, 9780)
      ..addSegment(2456);
    const result = AnalysisResult(
        durationMs: 9825,
        timesMs: [4624, 9000],
        scores: [0.56, 0.56],
        modelMs: 0,
        extractMs: 0,
        inferMs: 0,
        totalMs: 0,
        truncated: false,
        cancelled: false);
    final segments = buildProposedSegments(
        timesMs: result.timesMs,
        scores: result.scores,
        model: const SportModel(
            id: 'test',
            displayName: 'テスト',
            enter: 0.5,
            exit: 0.4,
            smoothWindow: 1,
            frameIntervalMs: 1000,
            preRollMs: 0,
            postRollMs: 1000,
            intercept: 0,
            coefficients: []),
        durationMs: proposalDurationMs(item, result.durationMs));
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    showDialog<void>(
        context: tester.element(find.byType(Scaffold)),
        builder: (_) => AnalysisResultDialog(
            result: result,
            segments: segments,
            sportId: 'test',
            fromSaved: false,
            onApply: () => applyProposedSegments(item, segments)));
    await tester.pumpAndSettle();
    expect(find.textContaining('00:04.624 〜 00:09.824'), findsOneWidget);
    await tester.tap(find.text('区間として追加'));
    await tester.pumpAndSettle();
    expect(find.byType(AnalysisResultDialog), findsNothing);
    expect(item.activeSegment, 2);
    expect([item.startMs, item.endMs], [4624, 9824]);
  });

  test('AIの終了が再生側の末尾を1ms超えても既存の2区間を残して区間3を選択する', () {
    final item = video(durationMs: 9824)
      ..setRange(2456, 9780)
      ..addSegment(2456);
    final applied = applyProposedSegments(item, const [
      ProposedSegment(4624, 9825, 0.56),
    ]);
    expect(applied.added, 1);
    expect(ranges(item), [
      [2456, 9780],
      [2456, 7456],
      [4624, 9824],
    ]);
    expect(item.activeSegment, 2);
    expect(item.endMs! - item.startMs!, 5200);
  });

  test('補正後に100ms未満の提案があれば途中まで登録せず選択も維持する', () {
    final item = video(durationMs: 9824)..setRange(2456, 7456);
    expect(
        () => applyProposedSegments(item, const [
              ProposedSegment(1000, 2000, 0.8),
              ProposedSegment(9750, 9850, 0.8),
            ]),
        throwsArgumentError);
    expect(ranges(item), [
      [2456, 7456]
    ]);
    expect(item.activeSegment, 0);
  });

  test('範囲指定の追加は長さ・最短区間・上限を検証する', () {
    final item = video(durationMs: 10000);
    expect(item.addSegmentRange(1000, 3000), 1);
    expect(item.startMs, 1000);
    expect(() => item.addSegmentRange(-1, 500), throwsArgumentError);
    expect(() => item.addSegmentRange(0, 10001), throwsArgumentError);
    expect(() => item.addSegmentRange(0, 50), throwsArgumentError);
    expect(() => ClipItem('b.mp4').addSegmentRange(0, 1000), throwsStateError);
    while (item.segments.length < ClipItem.maxSegments) {
      item.addSegmentRange(0, 1000);
    }
    expect(() => item.addSegmentRange(0, 1000), throwsStateError);
  });

  test('触っていない初期区間の判定', () {
    final item = video();
    expect(item.isUntouchedDefault, isTrue);
    item.setRange(0, 5000);
    expect(item.isUntouchedDefault, isFalse);
    final saved = video();
    saved.output = 'saved.mp4';
    expect(saved.isUntouchedDefault, isFalse);
    expect(ClipItem('c.mp4').isUntouchedDefault, isFalse);
  });

  test('初期状態なら提案で置き換え、最初の区間を選ぶ', () {
    final item = video();
    final applied = applyProposedSegments(item, proposals(3));
    expect(applied.added, 3);
    expect(applied.skipped, 0);
    expect(applied.replaced, isTrue);
    expect(ranges(item), [
      [0, 1000],
      [2000, 3000],
      [4000, 5000],
    ]);
    expect(item.activeSegment, 0);
  });

  test('編集済みなら既存を残して後ろに足す', () {
    final item = video();
    item.setRange(10000, 12000);
    item.output = 'saved.mp4';
    final applied = applyProposedSegments(item, proposals(2));
    expect(applied.replaced, isFalse);
    expect(applied.added, 2);
    expect(ranges(item), [
      [10000, 12000],
      [0, 1000],
      [2000, 3000],
    ]);
    expect(item.segments.first.output, 'saved.mp4');
    expect(item.activeSegment, 1);
  });

  test('上限を超える提案は追加せず件数を返す', () {
    final item = video();
    item.setRange(30000, 31000); // 初期状態ではなくする
    for (var i = 0; i < 18; i++) {
      item.addSegmentRange(40000 + i * 10, 40000 + i * 10 + 200);
    }
    expect(item.segments.length, 19);
    final applied = applyProposedSegments(item, proposals(5));
    expect(applied.added, 1);
    expect(applied.skipped, 4);
    expect(item.segments.length, ClipItem.maxSegments);
  });

  test('提案が0個なら何も変えない', () {
    final item = video();
    final applied = applyProposedSegments(item, const []);
    expect(applied.added, 0);
    expect(applied.replaced, isFalse);
    expect(ranges(item), [
      [0, 60000]
    ]);
  });

  test('キーフレームが粗すぎる動画では使わない', () {
    // 約1秒間隔：そのまま使える。
    expect(keyframesUsable([0, 950, 1900, 2850, 3800], 1000), isTrue);
    // 2秒間隔でも1秒指定の3倍以内なら使う（粒度は2秒になる）。
    expect(keyframesUsable([0, 2000, 4000, 6000], 1000), isTrue);
    // 5秒間隔は1秒指定に対して粗すぎる。
    expect(keyframesUsable([0, 5000, 10000, 15000], 1000), isFalse);
    // 同じ5秒間隔でも2秒指定なら許容範囲。
    expect(keyframesUsable([0, 5000, 10000, 15000], 2000), isTrue);
    // 1枚しかない・空・不正な間隔は使えない。
    expect(keyframesUsable([0], 1000), isFalse);
    expect(keyframesUsable([], 1000), isFalse);
    expect(keyframesUsable([0, 1000], 0), isFalse);
    // 一部だけ間隔が空いていても、中央値で判断する。
    expect(keyframesUsable([0, 1000, 2000, 3000, 20000], 1000), isTrue);
  });

  test('上限フレーム数を超える動画は間隔を広げる', () {
    // 1時間（3600枚）はそのまま。
    expect(
        resolveIntervalMs(durationMs: 3600000, wantedMs: 1000), 1000);
    // 2時間を1秒間隔にすると7200枚になるため2秒へ。
    expect(resolveIntervalMs(durationMs: 7200000, wantedMs: 1000), 2000);
    // 2秒指定でも上限内ならそのまま。
    expect(resolveIntervalMs(durationMs: 7200000, wantedMs: 2000), 2000);
    expect(resolveIntervalMs(durationMs: 0, wantedMs: 1000), 1000);
  });
}
