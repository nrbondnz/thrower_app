// A tiny simulated scene in the Scene Format
// (docs/thrower/stories/simulation-mode/Scene Format.md), for the
// SimulatedCamera tests: 8 × 6 px, 10 fps, each frame a solid grey whose
// level says which part and frame it is ([partGreys]). Not the real scenes
// (those are rendered by the PC simulator into assets/simulation/).
//
// The committed files in this folder were written by:
//   dart run test/fixtures/simulation/make_fixture.dart
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:thrower_app/camera/frame_pack.dart';

const fixtureFps = 10;
const fixtureWidth = 8;
const fixtureHeight = 6;

/// The grey level of each frame of each part, by file name. Looping parts
/// have 2 frames, parts played once 3, all well apart so a JPEG's few
/// levels of error can't confuse them.
const partGreys = {
  'still': [20, 30],
  'knife_in': [50, 60, 70],
  'knife_held': [100, 110],
  'knife_out': [130, 140, 150],
  'throwing': [170, 180, 190],
  'end': [230, 240],
};

const fixtureSuns = ['morning', 'midday'];

Uint8List greyJpeg(int level, {int width = fixtureWidth, int height = fixtureHeight}) => Uint8List.fromList(
    img.encodeJpg(img.Image(width: width, height: height)..clear(img.ColorRgb8(level, level, level)), quality: 100));

/// A part's frame pack.
Uint8List partPack(List<int> greys, {int fps = fixtureFps, int width = fixtureWidth, int height = fixtureHeight}) =>
    FramePack.build(
        width: width,
        height: height,
        fps: fps,
        jpegs: [for (final g in greys) greyJpeg(g, width: width, height: height)]);

String sceneJson(String sun) => const JsonEncoder.withIndent('  ').convert({
      'version': 1,
      'id': 'clear-winner',
      'sun': sun,
      'fps': fixtureFps,
      'width': fixtureWidth,
      'height': fixtureHeight,
      'boards': [
        {'player': 0, 'centre': [2.0, 3.0], 'outerRadii': [1.5, 1.2], 'angleDeg': 0.0},
        {'player': 1, 'centre': [6.0, 3.0], 'outerRadii': [1.5, 1.2], 'angleDeg': 0.0},
      ],
      'throws': [
        {'player': 0, 'stuckAtMs': 200, 'stuck': true, 'score': 3},
        {'player': 1, 'stuckAtMs': 100, 'stuck': true, 'score': 4},
      ],
      'winner': 1,
    });

String indexJson() => const JsonEncoder.withIndent('  ').convert({
      'version': 1,
      'scenes': [
        {'id': 'clear-winner', 'name': 'Clear winner', 'description': 'Player 2 is clearly first', 'suns': fixtureSuns},
      ],
    });

/// Every file of the fixture, by its path under the scenes' folder.
Map<String, Uint8List> fixtureFiles() => {
      'index.json': utf8.encode(indexJson()),
      for (final sun in fixtureSuns) ...{
        'clear-winner/$sun/scene.json': utf8.encode(sceneJson(sun)),
        for (final MapEntry(:key, :value) in partGreys.entries) 'clear-winner/$sun/$key.tfrm': partPack(value),
      },
    };

void main() {
  final root = Directory('test/fixtures/simulation');
  for (final MapEntry(:key, :value) in fixtureFiles().entries) {
    File('${root.path}/$key')
      ..createSync(recursive: true)
      ..writeAsBytesSync(value);
  }
  stdout.writeln('Wrote the simulation fixture to ${root.path}');
}
