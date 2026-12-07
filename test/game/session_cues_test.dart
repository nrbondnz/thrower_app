import 'package:flutter_test/flutter_test.dart';
import 'package:thrower_app/game/session_cues.dart';

/// Simulation-mode story, Task 4: the session's cues, published by the
/// screens for whoever follows them.
void main() {
  test('a cue reaches every listener at the moment it is published', () {
    final cues = SessionCues();
    addTearDown(cues.dispose);
    final a = <SessionCue>[], b = <SessionCue>[];
    cues.cues.listen(a.add);
    cues.cues.listen(b.add);
    cues.publish(SessionCue.placeKnife);
    cues.publish(SessionCue.go);
    // No awaiting: delivered synchronously, so "go" acts at once.
    expect(a, [SessionCue.placeKnife, SessionCue.go]);
    expect(b, a);
  });

  test('with no one listening, publishing does nothing', () {
    final cues = SessionCues();
    addTearDown(cues.dispose);
    cues.publish(SessionCue.reset);
    final heard = <SessionCue>[];
    cues.cues.listen(heard.add);
    expect(heard, isEmpty, reason: 'cues are not kept for late listeners');
  });

  test('after dispose, publishing is ignored', () {
    final cues = SessionCues()..dispose();
    expect(() => cues.publish(SessionCue.go), returnsNormally);
  });
}
