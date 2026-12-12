import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite_clipper_flutter/ai_segments.dart';
import 'package:kite_clipper_flutter/analysis_dialogs.dart';
import 'package:kite_clipper_flutter/analysis_service.dart';
import 'package:kite_clipper_flutter/clip_session.dart';
import 'package:kite_clipper_flutter/language.dart';
import 'package:kite_clipper_flutter/marks.dart';
import 'package:kite_clipper_flutter/omakase.dart';

const result = AnalysisResult(
    durationMs: 10000,
    timesMs: [0, 4000, 5000, 6000, 9000],
    scores: [0.1, 0.1, 0.1, 0.1, 0.1],
    scoresByModel: {'mark_trick': [0.1, 0.6, 0.9, 0.7, 0.1]},
    modelMs: 0,
    extractMs: 0,
    inferMs: 0,
    totalMs: 0,
    truncated: false,
    cancelled: false);

void main() {
  tearDown(() => displayLanguage = Language.ja);

  test('動画の両端を切り詰め、接する候補をまとめて離れた技を分ける', () {
    final clips = buildTrickSegments(
        timesMs: [0, 2000, 3000, 9000, 10000],
        scores: [0.6, 0.8, 0.59, 0.7, 0.9],
        threshold: 0.6,
        durationMs: 10000);
    expect(clips.map((c) => [c.startMs, c.endMs]), [
      [0, 3000],
      [8000, 10000],
    ]);
    expect(clips.first.meanScore, closeTo(0.7, 0.001));
    expect(buildTrickSegments(
        timesMs: [100], scores: [0.59], threshold: 0.6, durationMs: 5000),
        isEmpty);
  });

  testWidgets('保存済みのトリックで4〜6秒の技を検出し、確認後に区間3を選ぶ', (tester) async {
    final item = ClipItem('test.mp4')
      ..setDuration(10000)
      ..setRange(0, 2000)
      ..addSegmentRange(8000, 9000);
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final context = tester.element(find.byType(Scaffold));
    final selection = showDialog<AnalysisRequest>(
        context: context,
        builder: (_) => const AnalysisStartDialog(
            sportId: 'kite', allowTricks: true, savedHasTricks: true,
            savedSportId: 'kite', savedIntervalMs: 1000));
    await tester.pumpAndSettle();
    await tester.tap(find.text('トリック'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存済みを使う'));
    await tester.pumpAndSettle();
    final request = (await selection)!;
    expect(request.useTricks, isTrue);
    expect(request.reanalyze, isFalse);
    final sport = SportModel.fromJson(
        File('assets/models/kite.json').readAsStringSync());
    final json = File('assets/models/mark_trick.json').readAsStringSync();
    final threshold = markThreshold(json, SportModel.fromJson(json));
    expect(const AnalysisRequest('kite', 1000)
        .proposalsFor(result, sport, result.durationMs, threshold), isEmpty);
    final proposals = request.proposalsFor(
        result, sport, result.durationMs, threshold)!;
    void open() {
      showDialog<void>(
          context: context,
          builder: (_) => AnalysisResultDialog(
              result: result, segments: proposals, sportId: request.sportId,
              useTricks: request.useTricks, fromSaved: true,
              onApply: () => applyProposedSegments(item, proposals)));
    }
    open();
    await tester.pumpAndSettle();
    expect(find.textContaining('00:03.000 〜 00:07.000'), findsOneWidget);
    await tester.tap(find.text('閉じる'));
    await tester.pumpAndSettle();
    expect(item.segments.length, 2);
    expect(item.activeSegment, 1);
    open();
    await tester.pumpAndSettle();
    await tester.tap(find.text('区間として追加'));
    await tester.pumpAndSettle();
    expect(item.activeSegment, 2);
    expect(item.segments.map((s) => [s.startMs, s.endMs]), [
      [0, 2000], [8000, 9000], [3000, 7000]
    ]);
  });

  testWidgets('古い解析には再解析が必要で、対象外の競技に切り替えると判定を戻す', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final selection = showDialog<AnalysisRequest>(
        context: tester.element(find.byType(Scaffold)),
        builder: (_) => const AnalysisStartDialog(
            sportId: 'kite_static', allowTricks: true,
            savedSportId: 'kite_static', savedIntervalMs: 1000));
    await tester.pumpAndSettle();
    await tester.tap(find.text('トリック'));
    await tester.pumpAndSettle();
    expect(find.text('保存済みを使う'), findsNothing);
    await tester.tap(find.text('wing'));
    await tester.pumpAndSettle();
    expect(find.text('トリック'), findsNothing);
    await tester.tap(find.text('解析する'));
    await tester.pumpAndSettle();
    expect((await selection)!.useTricks, isFalse);
  });

  testWidgets('おまかせでトリックを選びONにすると判定方法も返す', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final request = showDialog<AnalysisRequest>(
        context: tester.element(find.byType(Scaffold)),
        builder: (_) => AnalysisStartDialog.omakase(const OmakaseSettings()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('トリック'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ONにする'));
    await tester.pumpAndSettle();
    expect((await request)!.useTricks, isTrue);
  });

  testWidgets('英語の小画面でもおまかせの前回設定を復元し対象外の競技では隠す', (tester) async {
    displayLanguage = Language.en;
    await tester.binding.setSurfaceSize(const Size(340, 610));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: AnalysisStartDialog.omakase(
        const OmakaseSettings(sportId: 'kite_static', useTricks: true))));
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Tricks')).selected, isTrue);
    await tester.tap(find.text('wing'));
    await tester.pumpAndSettle();
    expect(find.text('Tricks'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('英語の小画面で検出0件なら追加できない', (tester) async {
    displayLanguage = Language.en;
    await tester.binding.setSurfaceSize(const Size(340, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: AnalysisResultDialog(
        result: result, segments: const [], sportId: 'kite',
        useTricks: true, fromSaved: true, onApply: () => fail('追加されました'))));
    expect(find.textContaining('No tricks found'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    expect(tester.takeException(), isNull);
  });
}
