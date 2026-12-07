// PROTOTYPE (reset plan ticket 15, Scoring check): builds
// assets/simulation/scoring-check/ from scoring_check_select.py's selection:
// each set's empty board, calibration knife and chosen throws as lossless PNG
// (decoded with the same JPEG decoder as the harness, so the pixels match), an
// index.json (no answers: the phone works them out), and the harness's own
// answers as test/prototype/scoring_check_expected.json for the match test.
// Skipped unless SC_SELECTION is set.
//
//   SC_SELECTION=selection.json flutter test test/prototype/scoring_check_assets_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  final sel = Platform.environment['SC_SELECTION'];
  test('build the Scoring check assets', () {
    final sets = (jsonDecode(File(sel!).readAsStringSync()) as List).cast<Map<String, dynamic>>();
    const root = 'assets/simulation/scoring-check';
    final dir = Directory(root);
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    void png(String from, String to) =>
        File(to).writeAsBytesSync(img.encodePng(img.decodeJpg(File(from).readAsBytesSync())!, level: 9));
    final index = <Map<String, dynamic>>[];
    final expected = <String, dynamic>{};
    for (final s in sets) {
      final id = s['id'] as String, folder = s['folder'] as String;
      Directory('$root/$id').createSync(recursive: true);
      final key = jsonDecode(File('$folder/key.json').readAsStringSync()) as Map<String, dynamic>;
      png('$folder/before.jpg', '$root/$id/before.png');
      png('$folder/calib.jpg', '$root/$id/calib.png');
      final throws = <Map<String, dynamic>>[];
      for (final t in (s['throws'] as List).cast<Map<String, dynamic>>()) {
        final name = 't${(t['index'] as int).toString().padLeft(3, '0')}.png';
        png('$folder/${t['file']}', '$root/$id/$name');
        throws.add({
          'file': name, 'index': t['index'], 'ring': t['ring'], 'angleDeg': t['angleDeg'], 'pitchDeg': t['pitchDeg'],
          'yawDeg': t['yawDeg'], 'truth': t['score'], 'entry': t['entry'], 'worn': t['worn'], 'case': t['case'],
        });
        expected['$id/${t['index']}'] = t['harness'];
      }
      index.add({
        'id': id, 'set': s['set'], 'knife': s['knife'], 'sun': s['sun'], 'framing': s['framing'],
        'width': key['width'], 'height': key['height'], 'appScale': key['appScale'], 'board': key['board'],
        'throws': throws,
      });
    }
    File('$root/index.json').writeAsStringSync(const JsonEncoder.withIndent(' ').convert({'format': 'scoring-check-1', 'sets': index}));
    File('test/prototype/scoring_check_expected.json').writeAsStringSync(const JsonEncoder.withIndent(' ').convert(expected));
  }, skip: sel == null ? 'Set SC_SELECTION to rebuild the assets' : null, timeout: const Timeout(Duration(minutes: 30)));
}
