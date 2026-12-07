import 'dart:async';

/// A moment in a throwing session that something outside the screen may
/// want to follow: the screens and panels say what is happening, and know
/// nothing about who listens (simulation-mode story, Task 4).
///
/// Today the only listener is the pretend camera (`SimulatedCamera`), which
/// plays the matching part of a simulated scene; `lib/providers.dart`
/// connects the two, so neither the screens nor the camera layer know about
/// the other. A real camera has no use for cues and isn't told.
enum SessionCue {
  /// The calibration knife panel asks for a knife in the bull of each board.
  placeKnife,

  /// The calibration knife panel asks for the knife to be taken out.
  removeKnife,

  /// The start signal's "go".
  go,

  /// Back to empty boards, ready for the next round (Quick draw's
  /// **Next round**), or a new session (Play's **New game** and **Reset
  /// game**).
  reset,

  /// Play: throwing may start (the light check and the calibration knife
  /// are both done). Published each time throwing is allowed again; a
  /// listener ignores it while throwing is going on.
  play,
}

/// The app's one channel of [SessionCue]s (`sessionCuesProvider`): screens
/// [publish], and whoever cares listens to [cues].
///
/// Delivered synchronously, so a listener acts on "go" at the moment it is
/// published, not a frame later. A listener mustn't publish in turn.
class SessionCues {
  final _controller = StreamController<SessionCue>.broadcast(sync: true);

  /// Every cue published from now on (none are kept for late listeners).
  Stream<SessionCue> get cues => _controller.stream;

  /// Tells whoever listens; nothing happens if no one does.
  void publish(SessionCue cue) {
    if (!_controller.isClosed) _controller.add(cue);
  }

  void dispose() => _controller.close();
}
