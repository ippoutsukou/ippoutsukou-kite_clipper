import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite_clipper_flutter/guide.dart';
import 'package:kite_clipper_flutter/language.dart';
import 'package:kite_clipper_flutter/save_actions.dart';

import 'package:kite_clipper_flutter/range_timeline.dart';
import 'package:kite_clipper_flutter/marks.dart';

void main() {
  test('採用と除外は画像の下にだけ実線と破線で表示する', () async {
    final recorder = ui.PictureRecorder();
    const painter = RangeShade(
        start: 0,
        end: 1,
        others: [RangeValues(0, .4), RangeValues(.5, 1)],
        otherIncluded: [true, false]);
    painter.paint(Canvas(recorder), const Size(148, 74));
    final picture = recorder.endRecording();
    final image = await picture.toImage(148, 74);
    final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    int pixel(int x, int y) => data.getUint32((y * 148 + x) * 4);
    for (var x = 26; x < 122; x++) {
      expect(pixel(x, 30), 0);
    }
    expect(pixel(32, 64), 0xffb020ff);
    expect(pixel(45, 64), 0xffb020ff);
    expect(pixel(77, 64), 0x475569ff);
    expect(pixel(83, 64), 0);
    expect(pixel(90, 64), 0x475569ff);
    image.dispose();
    picture.dispose();
  });

  test('除外状態だけ変わった場合も下の線を描き直す', () {
    const before = RangeShade(
        start: 0, end: 1, others: [RangeValues(.1, .2)], otherIncluded: [true]);
    const after = RangeShade(
        start: 0,
        end: 1,
        others: [RangeValues(.1, .2)],
        otherIncluded: [false]);
    expect(after.shouldRepaint(before), isTrue);
    expect(SegmentMark.person.color, const Color(0xff9333ea));
    expect(SegmentMark.trick.color, const Color(0xffdc2626));
  });

  test('Androidの診断は理由と形式を保持して翻訳する', () {
    displayLanguage = Language.en;
    addTearDown(() => displayLanguage = Language.ja);
    expect(platformMessage('理由：アクセスが拒否されました'), 'Reason: Access denied');
    expect(platformMessage('形式がそろっていません：H264 と H265'),
        'Incompatible formats: H264 vs H265');
  });
  test('自動は地域を優先し、地域がないときだけ言語を使う', () {
    expect(resolveLanguage(Language.automatic, const Locale('en', 'JP')),
        Language.ja);
    expect(resolveLanguage(Language.automatic, const Locale('ja', 'GB')),
        Language.en);
    expect(
        resolveLanguage(Language.automatic, const Locale('ja')), Language.ja);
    expect(
        resolveLanguage(Language.automatic, const Locale('fr')), Language.en);
    expect(resolveLanguage(Language.en, const Locale('ja', 'JP')), Language.en);
    expect(resolveLanguage(Language.ja, const Locale('en', 'US')), Language.ja);
  });

  testWidgets('言語メニューから英語を選べる', (tester) async {
    Language? selected;
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => TextButton(
                onPressed: () async {
                  selected = await chooseLanguage(context);
                },
                child: const Text('Language')))));
    await tester.tap(find.text('Language'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(selected, Language.en);
  });

  for (final choice in [Language.ja, Language.en]) {
    testWidgets('初回ガイドの5ページとヘルプの直接移動 $choice', (tester) async {
      displayLanguage = choice;
      addTearDown(() => displayLanguage = Language.ja);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 568);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: Builder(
                  builder: (context) => Column(children: [
                        TextButton(
                            onPressed: () => showGuide(context),
                            child: Text(guideLabel)),
                        TextButton(
                            onPressed: () => showGuide(context, help: true),
                            child: Text(helpLabel)),
                      ])))));
      Future<void> press(String label) async {
        final target = find.text(label).last;
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      await press(guideLabel);
      for (var i = 1; i <= 5; i++) {
        expect(find.text('$i / 5'), findsOneWidget);
        if (i == 2 || i == 3) {
          expect(find.byType(TimelineLegend), findsOneWidget);
          final example =
              tester.widgetList<RangeTimeline>(find.byType(RangeTimeline)).last;
          expect(example.otherIncluded, [true, false]);
          expect(example.marks, contains(SegmentMark.trick));
          expect(example.otherMarks.first, contains(SegmentMark.person));
          expect(find.text(SegmentMark.person.label), findsOneWidget);
        }
        await press(i < 5 ? tr('次へ', 'Next') : tr('さっそく使ってみる', 'Get Started'));
      }
      await press(helpLabel);
      await press(tr('採用区間を個別に保存する', 'Save separate clips'));
      expect(find.text('4 / 5'), findsOneWidget);
      await press(tr('戻る', 'Back'));
      expect(find.text('3 / 5'), findsOneWidget);
    });

    testWidgets('保存ボタンの全文を狭い画面でも表示 $choice', (tester) async {
      displayLanguage = choice;
      addTearDown(() => displayLanguage = Language.ja);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final width in [320.0, 360.0, 390.0, 560.0, 800.0, 1280.0]) {
        tester.view.physicalSize = Size(width, 640);
        for (final scale in [1.0, 1.5]) {
          await tester.pumpWidget(MaterialApp(
              home: Scaffold(
                  body: MediaQuery(
                      data:
                          MediaQueryData(textScaler: TextScaler.linear(scale)),
                      child: const SaveActions(label: Text('demo.mp4'))))));
          expect(tester.takeException(), isNull);
          for (final label in [individualLabel, mergeLabel]) {
            final rect = tester.getRect(find.text(label));
            expect(rect.left, greaterThanOrEqualTo(0));
            expect(rect.right, lessThanOrEqualTo(width));
            expect(rect.bottom, lessThanOrEqualTo(640));
          }
        }
      }
    });
  }
}
