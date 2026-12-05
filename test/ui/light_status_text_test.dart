import 'package:flutter_test/flutter_test.dart';
import 'package:thrower_app/ui/watch_status.dart';
import 'package:thrower_app/vision/light_meter.dart';

void main() {
  test('says measuring until there is a verdict', () {
    expect(lightStatusText(LightReading.unknown), 'Light: measuring…');
  });

  test('names the verdict, then the numbers behind it', () {
    const dark = LightReading(measuring: false, problem: LightProblem.tooDark, mean: 31.4, contrast: 12, noise: 3);
    final text = lightStatusText(dark);
    expect(text, startsWith('Light: too dark ('));
    expect(text, contains('mean 31'));
    expect(text, contains('contrast 12'));
  });

  test('good light reads good', () {
    const good = LightReading(measuring: false, mean: 130, contrast: 80, noise: 1.5);
    expect(lightStatusText(good), startsWith('Light: good ('));
  });
}
