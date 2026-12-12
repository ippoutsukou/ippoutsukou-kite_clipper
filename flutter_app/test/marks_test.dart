import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite_clipper_flutter/ai_segments.dart';
import 'package:kite_clipper_flutter/batch_plan.dart';
import 'package:kite_clipper_flutter/clip_session.dart';
import 'package:kite_clipper_flutter/language.dart';
import 'package:kite_clipper_flutter/marks.dart';
import 'package:kite_clipper_flutter/merge_dialogs.dart';
import 'package:kite_clipper_flutter/merge_plan.dart';
import 'package:kite_clipper_flutter/merge_service.dart';
import 'package:kite_clipper_flutter/segment_list.dart';
import 'package:kite_clipper_flutter/session_store.dart';

const _thresholds = {SegmentMark.trick: 0.5, SegmentMark.person: 0.6};

AnalysisRecord _record() => const AnalysisRecord(
      sportId: 'kite',
      intervalMs: 1000,
      durationMs: 10000,
      timesMs: [0, 1000, 2000, 3000, 4000, 5000],
      scores: [0.1, 0.9, 0.9, 0.1, 0.1, 0.1],
      markScores: {
        'mark_trick': [0.0, 0.2, 0.7, 0.1, 0.0, 0.0],
        'mark_person': [0.0, 0.0, 0.0, 0.0, 0.65, 0.0],
      },
    );

void main() {
  group('区間の印', () {
    test('区間の中のコマがしきい値以上なら印を付ける', () {
      final record = _record();
      expect(segmentMarks(record, 1000, 3000, _thresholds), {SegmentMark.trick});
      expect(segmentMarks(record, 3500, 6000, _thresholds), {SegmentMark.person});
      expect(segmentMarks(record, 0, 5000, _thresholds),
          {SegmentMark.trick, SegmentMark.person});
      expect(segmentMarks(record, 2500, 3500, _thresholds), isEmpty);
    });

    test('範囲を直すと、その範囲で付け直す', () {
      final record = _record();
      expect(segmentMarks(record, 0, 1500, _thresholds), isEmpty);
      expect(segmentMarks(record, 0, 2000, _thresholds), {SegmentMark.trick});
    });

    test('解析結果・印の点数・しきい値がなければ印なし', () {
      expect(segmentMarks(null, 0, 5000, _thresholds), isEmpty);
      const plain = AnalysisRecord(
          sportId: 'kite',
          intervalMs: 1000,
          durationMs: 3000,
          timesMs: [0, 1000],
          scores: [0.9, 0.9]);
      expect(segmentMarks(plain, 0, 3000, _thresholds), isEmpty);
      expect(segmentMarks(_record(), 0, 5000, const {}), isEmpty);
    });

    test('手で足した区間も、解析済みなら範囲の点数で印が付く（20260704_163024 の実測値）', () {
      // アプリで解析した 20260704_163024.mp4 の①の点数（空中の印は 5.5〜9.0秒）。
      const record = AnalysisRecord(
          sportId: 'kite',
          intervalMs: 1000,
          durationMs: 9984,
          timesMs: [0, 950, 1923, 2874, 3824, 4773, 5723, 6673, 7623, 8572, 9521],
          scores: [0.4, 0.4, 0.48, 0.53, 0.45, 0.48, 0.51, 0.52, 0.6, 0.58, 0.59],
          markScores: {
            'mark_trick': [0.406, 0.334, 0.437, 0.414, 0.376, 0.449, 0.444, 0.627, 0.742, 0.647, 0.573],
            'mark_person': [0.16, 0.112, 0.183, 0.137, 0.087, 0.131, 0.176, 0.158, 0.28, 0.292, 0.246],
          });
      const thresholds = {SegmentMark.trick: 0.6, SegmentMark.person: 0.55};
      final item = ClipSession().add(['20260704_163024.mp4']).single;
      item.setDuration(9984);
      item.analysis = record;
      // 「区間を追加」は再生位置から5秒。空中の場面にかかれば①、かからなければ印なし。
      item.addSegment(0);
      expect(segmentMarks(record, item.current!.startMs, item.current!.endMs, thresholds), isEmpty);
      item.addSegment(4723);
      expect(segmentMarks(record, item.current!.startMs, item.current!.endMs, thresholds),
          {SegmentMark.trick});
      // 解析していない動画では、手で足した区間に印は付かない。
      expect(segmentMarks(null, 4723, 9723, thresholds), isEmpty);
    });

    test('印に使う競技はカイトだけ', () {
      expect(marksSupported('kite'), isTrue);
      expect(marksSupported('kite_static'), isTrue);
      expect(marksSupported('wing'), isFalse);
    });

    test('解析結果から印のモデルの点数だけを取り出す', () {
      final picked = pickMarkScores({
        'kite': [0.1],
        'wing': [0.2],
        'mark_trick': [0.3],
      });
      expect(picked.keys, ['mark_trick']);
    });

    test('mark_threshold があればそれを、なければ enter をしきい値にする', () {
      final coef = List.filled(512, 0).join(',');
      final withThreshold =
          '{"schema_version":1,"id":"mark_trick","mark_threshold":0.35,"enter":0.35,"exit":0.28,"coef":[$coef]}';
      expect(markThreshold(withThreshold, SportModel.fromJson(withThreshold)), 0.35);
      final without =
          '{"schema_version":1,"id":"mark_trick","enter":0.45,"exit":0.3,"coef":[$coef]}';
      expect(markThreshold(without, SportModel.fromJson(without)), 0.45);
    });
  });

  group('作業記録', () {
    test('チェックと印の点数を残して戻せる', () {
      final session = ClipSession();
      final item = session.add(['a.mp4']).single;
      item.setDuration(10000);
      item.setRange(0, 3000);
      item.addSegmentRange(4000, 6000);
      item.segments.last.included = false;
      item.analysis = _record();
      final restored = decodeSession(encodeSession(session)).session.items.single;
      expect(restored.segments.map((s) => s.included).toList(), [true, false]);
      expect(restored.analysis!.markScores['mark_trick'],
          [0.0, 0.2, 0.7, 0.1, 0.0, 0.0]);
    });

    test('印の点数が壊れていても、解析結果と区間は残す', () {
      final json = _record().toJson()..['markScores'] = {'mark_trick': [0.1]};
      final record = AnalysisRecord.fromJson(json);
      expect(record.markScores, isEmpty);
      expect(record.scores.length, 6);
    });

    test('前の版の記録（チェックなし）はすべてチェックありで戻る', () {
      final session = ClipSession();
      session.add(['a.mp4']).single.setDuration(5000);
      final text = encodeSession(session);
      expect(text.contains('included'), isFalse);
      expect(decodeSession(text).session.items.single.segments.single.included,
          isTrue);
    });
  });

  group('チェックを外した区間', () {
    test('すべて保存・1本にまとめるから外し、数を出す', () {
      final session = ClipSession();
      final item = session.add(['a.mp4']).single;
      item.setDuration(10000);
      item.setRange(0, 2000);
      item.addSegmentRange(3000, 5000);
      item.addSegmentRange(6000, 8000);
      item.segments[1].included = false;
      final batch = BatchPlan.from(session.items);
      expect(batch.entries.map((e) => e.segmentNumber).toList(), [1, 3]);
      expect(batch.uncheckedSegments, 1);
      // ファイル名の区間番号は画面の番号のまま
      expect(batch.entries.last.fileName, '001_a_区間3.mp4');
      final merge = MergePlan.from(session.items, exists: (_) => true);
      expect(merge.entries.length, 2);
      expect(merge.uncheckedSegments, 1);
    });
  });

  group('区間の一覧', () {
    test('一覧の順に並べ、提案0個で対象外の動画と長さ未確認の動画は出さない', () {
      final session = ClipSession();
      final items = session.add(['a.mp4', 'none.mp4', 'unopened.mp4', 'b.mp4']);
      items[0].setDuration(10000);
      items[0].setRange(0, 2000);
      items[0].addSegmentRange(3000, 5000);
      items[1].setDuration(5000);
      items[1].noProposals = true;
      items[3].setDuration(4000);
      final rows = buildSegmentRows(session.items, (item, segment) =>
          segment.startMs == 3000 ? {SegmentMark.trick} : const {});
      expect(rows.map((r) => '${r.listNumber}#${r.segmentNumber}').toList(),
          ['1#1', '1#2', '4#1']);
      expect(rows.where(SegmentFilter.trick.accepts).length, 1);
      expect(rows.where(SegmentFilter.none.accepts).length, 2);
      expect(rows.where(SegmentFilter.person.accepts), isEmpty);
    });

    for (final locale in [Language.ja, Language.en]) {
      testWidgets('一括ボタンは狭い画面でも表示中の区間だけに作用する $locale', (tester) async {
        displayLanguage = locale;
        addTearDown(() => displayLanguage = Language.ja);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 800);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final item = ClipSession().add(['demo.mp4']).single;
        item.setDuration(10000);
        item.setRange(0, 2000);
        item.addSegmentRange(3000, 5000);
        await tester.pumpWidget(MaterialApp(
            home: SegmentListPage(
                items: [item],
                marksOf: (_, s) => s.startMs == 0 ? {SegmentMark.trick} : {},
                canMerge: true,
                onChanged: () {},
                extract: (_, __) async => null)));
        await tester.tap(find.text('${SegmentMark.trick.label} 1'));
        await tester.pumpAndSettle();
        final select = find.byIcon(Icons.check_box_outlined);
        final clear = find.byIcon(Icons.check_box_outline_blank);
        expect(tester.getTopLeft(clear).dy, greaterThan(tester.getTopLeft(select).dy));
        await tester.tap(clear);
        await tester.pumpAndSettle();
        expect(item.segments.map((s) => s.included), [false, true]);
        await tester.tap(select);
        await tester.pumpAndSettle();
        expect(item.segments.map((s) => s.included), [true, true]);
        await tester.tap(find.text('${SegmentMark.person.label} 0'));
        await tester.pumpAndSettle();
        for (final icon in [select, clear]) {
          final button = find.ancestor(of: icon,
              matching: find.byWidgetPredicate((w) => w is ButtonStyleButton));
          expect(tester.widget<ButtonStyleButton>(button).onPressed, isNull);
        }
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('チェックを外すと区間に反映し、行を押すとその区間を返す', (tester) async {
      final session = ClipSession();
      final item = session.add(['a.mp4']).single;
      item.setDuration(10000);
      item.setRange(0, 2000);
      item.addSegmentRange(3000, 5000);
      var changed = 0;
      SegmentListResult? result;
      await tester.pumpWidget(MaterialApp(
          home: Builder(
              builder: (context) => TextButton(
                  onPressed: () async {
                    result = await Navigator.push<SegmentListResult>(
                        context,
                        MaterialPageRoute(
                            builder: (_) => SegmentListPage(
                                items: session.items,
                                marksOf: (_, s) => s.startMs == 3000
                                    ? {SegmentMark.trick}
                                    : const {},
                                canMerge: true,
                                onChanged: () => changed++,
                                extract: (_, __) async => null)));
                  },
                  child: const Text('open')))));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.textContaining('区間2個'), findsOneWidget);
      expect(find.text('①トリック'), findsWidgets);
      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      expect(item.segments.first.included, isFalse);
      expect(changed, 1);
      expect(find.textContaining('チェックした1個を1本にまとめる'), findsOneWidget);
      await tester.tap(find.textContaining('区間2').last);
      await tester.pumpAndSettle();
      expect(result, isA<OpenSegment>());
      expect((result as OpenSegment).index, 1);
    });
  });

  group('目次', () {
    test('区間の長さを足して、まとめた動画ごとの開始時刻を出す', () {
      final chapters = buildChapters([5000, 3000, 4000], [
        [0, 2],
        [1]
      ]);
      expect(
          chapters
              .map((c) => '${c.outputIndex}:${c.entryIndex}@${c.startMs}')
              .toList(),
          ['0:0@0', '0:2@5000', '1:1@0']);
      expect(chapterTime(65000), '1:05');
      expect(chapterTime(3725000), '1:02:05');
    });

    test('目次の文字とファイルの名前', () {
      final session = ClipSession();
      final item = session.add(['C:/v/a.mp4']).single;
      item.setDuration(10000);
      item.setRange(0, 2000);
      item.addSegmentRange(3000, 5000);
      final entries = BatchPlan.from(session.items, includeSaved: true).entries;
      final outcome = MergeOutcome(
          outputs: const ['C:/out/kite_merged_20261130_101010.mp4'],
          lossless: true,
          elapsed: Duration.zero,
          chapters: buildChapters([2100, 1900], [
            [0, 1]
          ]),
          measured: true);
      final text = chapterText(outcome, entries, [
        const {},
        {SegmentMark.trick}
      ]);
      expect(text, contains('■ kite_merged_20261130_101010.mp4'));
      expect(text, contains('0:00  a.mp4 区間1（元動画の 0.0〜2.0秒）  印なし'));
      expect(text, contains('0:02  a.mp4 区間2（元動画の 3.0〜5.0秒）  ①トリック'));
      expect(chapterFilePath('C:/out/kite_merged_1.mp4'),
          'C:/out/kite_merged_1_目次.txt');
    });

    testWidgets('「この区間を直す」でその区間の番号を返す', (tester) async {
      final session = ClipSession();
      final item = session.add(['a.mp4']).single;
      item.setDuration(10000);
      item.setRange(0, 2000);
      item.addSegmentRange(3000, 5000);
      final entries = BatchPlan.from(session.items, includeSaved: true).entries;
      int? picked;
      await tester.pumpWidget(MaterialApp(
          home: Builder(
              builder: (context) => TextButton(
                  onPressed: () async {
                    picked = await showDialog<int>(
                        context: context,
                        builder: (_) => MergeResultDialog(
                            outcome: MergeOutcome(
                                outputs: const ['out.mp4'],
                                lossless: true,
                                elapsed: Duration.zero,
                                chapters: buildChapters([2000, 2000], [
                                  [0, 1]
                                ])),
                            entries: entries));
                  },
                  child: const Text('open')))));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('目次（時刻は目安）'), findsOneWidget);
      await tester.tap(find.text('この区間を直す').last);
      await tester.pumpAndSettle();
      expect(picked, 1);
    });
  });
}
