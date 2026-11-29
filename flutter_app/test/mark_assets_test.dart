import 'package:flutter_test/flutter_test.dart';
import 'package:kite_clipper_flutter/marks.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('同梱した印のモデル（①③）を読み込める', () async {
    final models = await loadMarkModels();
    expect(models.map((m) => m.mark).toList(),
        [SegmentMark.trick, SegmentMark.person]);
    for (final m in models) {
      expect(m.threshold, greaterThan(0));
      expect(m.model.coefficients.length, 512);
    }
  });
}
