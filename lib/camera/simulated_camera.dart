import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'camera_frame.dart';
import 'frame_pack.dart';
import 'recorded_camera.dart';
import 'simulated_scene.dart';
import 'target_camera.dart';

/// The parts a simulated scene comes in, each a [FramePack] in the scene's
/// folder (`docs/thrower/stories/simulation-mode/Scene Format.md`).
enum ScenePart {
  /// The empty boards, no one in view.
  still('still', loops: true),

  /// A hand pushes a knife into the bull of each board, then steps away.
  knifeIn('knife_in'),

  /// The boards with the calibration knives in, no one in view.
  knifeHeld('knife_held', loops: true),

  /// A hand takes the knives out, then steps away.
  knifeOut('knife_out'),

  /// From the start signal's "go" (its first frame): both throwers throw.
  throwing('throwing'),

  /// The boards after the throws, no one in view.
  end('end', loops: true);

  const ScenePart(this.file, {this.loops = false});

  /// The part's file name, without `.tfrm`.
  final String file;

  /// Loops until a cue; otherwise plays once, then [next].
  final bool loops;

  String get fileName => '$file.tfrm';

  /// The part that follows a part played once.
  ScenePart? get next => switch (this) {
        knifeIn => knifeHeld,
        knifeOut => still,
        throwing => end,
        _ => null,
      };
}

/// Reads one file of the simulated scenes, by its path under
/// `assets/simulation/` (such as `clear-winner/morning/still.tfrm`).
typedef SceneFileReader = Future<Uint8List> Function(String path);

/// The app's [SceneFileReader]: the scenes bundled with the beta build.
Future<Uint8List> readSimulationAsset(String path) async {
  final data = await rootBundle.load('assets/simulation/$path');
  return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
}

/// The frame on show, for the preview.
class SimulatedFrame {
  const SimulatedFrame(this.part, this.index, this.image);

  final ScenePart part;
  final int index;

  /// Owned by the camera and disposed when the next frame replaces it (as
  /// [RecordedFrame.image]). Null when the decoder makes no image (tests).
  final ui.Image? image;
}

/// A simulated scene played as if it were the phone's camera (simulation-mode
/// story): like a live camera it runs all the time, delivering a frame
/// (BGRA, already upright) every 1 / fps seconds, stamped on one monotonic
/// clock across all the parts.
///
/// It opens looping the empty boards ([ScenePart.still]); the cues move it
/// on, as the Scene Format says:
/// - [placeKnife]: from `still`, play `knife_in`, then loop `knife_held`;
/// - [removeKnife]: from `knife_held`, play `knife_out`, then loop `still`;
/// - [go]: play `throwing` from its first frame, then loop `end`;
/// - [reset]: back to looping `still`.
///
/// A cue that comes while a part is playing once waits for it to finish,
/// except [go] and [reset], which act at once. A cue that doesn't fit the
/// part (a knife out with no knife in) is ignored.
///
/// The camera knows nothing of the screens: `lib/providers.dart` turns the
/// session's cues (`SessionCues`) into these calls. Frames are decoded as
/// [RecordedCamera] decodes them (one at a time, skipping any it can't keep
/// up with), and each is stamped with its moment in the scene, so "go" plus
/// the answer key's `stuckAtMs` is when the knife shows.
class SimulatedCamera implements TargetCamera {
  SimulatedCamera(
    Map<ScenePart, FramePack> parts, {
    required this.scene,
    String? name,
    PlaybackClock? clock,
    bool autoTick = true,
    this.decoder = decodeFrameNatively,
  })  : name = name ?? scene.id,
        _parts = Map.of(parts),
        _now = clock ?? _systemClock() {
    final first = _parts[ScenePart.still];
    for (final p in ScenePart.values) {
      final pack = _parts[p];
      if (pack == null) throw FormatException('Scene ${scene.id}/${scene.sun}: no ${p.fileName}');
      if (pack.width != first!.width || pack.height != first.height || pack.fps != first.fps) {
        throw FormatException('Scene ${scene.id}/${scene.sun}: ${p.fileName} differs in size or frame rate');
      }
    }
    fps = first!.fps;
    width = first.width;
    height = first.height;
    _start(ScenePart.still, _now());
    tick();
    if (autoTick) {
      _timer = Timer.periodic(Duration(microseconds: 1000000 ~/ fps), (_) => tick());
    }
  }

  static PlaybackClock _systemClock() {
    final stopwatch = Stopwatch()..start();
    return () => stopwatch.elapsed;
  }

  /// Loads scene [info] in sun position [sun] (`<id>/<sun>/` under
  /// `assets/simulation/`).
  static Future<SimulatedCamera> load(SimulationSceneInfo info, String sun,
      {SceneFileReader read = readSimulationAsset, FrameDecoder decoder = decodeFrameNatively}) async {
    final folder = '${info.id}/$sun';
    final scene = SimulatedScene.parse(utf8.decode(await read('$folder/scene.json')));
    final packs = await Future.wait([for (final p in ScenePart.values) read('$folder/${p.fileName}')]);
    return SimulatedCamera(
      {for (final (i, p) in ScenePart.values.indexed) p: FramePack.parse(packs[i])},
      scene: scene,
      name: info.name,
      decoder: decoder,
    );
  }

  /// The answer key, and which scene and sun this is.
  final SimulatedScene scene;

  /// The scene's name, for the preview.
  final String name;
  final Map<ScenePart, FramePack> _parts;
  final PlaybackClock _now;

  /// Turns each frame's JPEG into pixels ([decodeFrameNatively] in the app).
  final FrameDecoder decoder;

  late final int fps;
  late final int width;
  late final int height;

  Timer? _timer;
  StreamController<CameraFrame>? _frames;
  var _disposed = false;

  /// The frame on show (for the preview).
  final current = ValueNotifier<SimulatedFrame?>(null);

  /// The part playing now.
  final part = ValueNotifier(ScenePart.still);

  Duration _partStart = Duration.zero;
  var _serial = 0;
  final _waiting = <_Cue>[];

  Uint8List? _bgra;
  _Want? _shown, _decoding, _queued, _delivered;
  Duration _lastStamp = Duration.zero;

  @override
  int get uprightRotation => 0;

  /// The scenes are JPEG frames, with block noise a live camera doesn't
  /// have (as [RecordedCamera.minChange]).
  @override
  int get minChange => 20;

  /// A simulated scene can't zoom: its pixels are all there is.
  @override
  double get maxZoom => 1;

  @override
  Duration get now => _now();

  @override
  double get zoom => 1;

  @override
  Future<void> setZoom(double level) async {}

  /// The calibration knife goes in.
  void placeKnife() => _cue(_Cue.placeKnife);

  /// The calibration knife comes out.
  void removeKnife() => _cue(_Cue.removeKnife);

  /// The start signal's "go": the throws start now.
  void go() => _cue(_Cue.go);

  /// Empty boards again, for the next round.
  void reset() => _cue(_Cue.reset);

  void _cue(_Cue cue) {
    if (_disposed) return;
    final now = _now();
    _finishParts(now);
    switch (cue) {
      case _Cue.go:
        _waiting.clear();
        _start(ScenePart.throwing, now);
      case _Cue.reset:
        _waiting.clear();
        _start(ScenePart.still, now);
      case _Cue.placeKnife || _Cue.removeKnife:
        if (part.value.loops) {
          _apply(cue, now);
        } else {
          _waiting.add(cue);
        }
    }
    tick();
  }

  /// Starts the part [cue] leads to from the looping part on show, if it
  /// fits that part.
  void _apply(_Cue cue, Duration at) {
    switch ((cue, part.value)) {
      case (_Cue.placeKnife, ScenePart.still):
        _start(ScenePart.knifeIn, at);
      case (_Cue.removeKnife, ScenePart.knifeHeld):
        _start(ScenePart.knifeOut, at);
      default:
        break;
    }
  }

  void _start(ScenePart next, Duration at) {
    part.value = next;
    _partStart = at;
    _serial++;
  }

  /// Moves on from parts played once that have finished by [now], each
  /// starting where the last ended, and acts on the cues that waited.
  void _finishParts(Duration now) {
    while (!part.value.loops) {
      final ends = _partStart + _parts[part.value]!.duration;
      if (now < ends) return;
      _start(part.value.next!, ends);
      while (_waiting.isNotEmpty && part.value.loops) {
        _apply(_waiting.removeAt(0), ends);
      }
    }
  }

  /// Moves to the frame for now and delivers it. Called every 1 / fps
  /// seconds (by a timer unless the camera was made with `autoTick: false`).
  @visibleForTesting
  void tick() {
    if (_disposed) return;
    final now = _now();
    _finishParts(now);
    final p = part.value;
    final pack = _parts[p]!;
    // The nearest frame (as RecordedCamera.tick): ticks come every 1 / fps
    // seconds, give or take timer jitter.
    final n = math.max(0, ((now - _partStart).inMicroseconds * fps + 500000) ~/ 1000000);
    // Played once, it holds its last frame until the next part starts.
    final frame = p.loops ? n : math.min(n, pack.frameCount - 1);
    _request(_Want(p, frame % pack.frameCount, _serial, frame,
        _partStart + Duration(microseconds: frame * 1000000 ~/ fps)));
  }

  /// Asks for a frame: delivered now if it is on show, otherwise decoded now
  /// or straight after the frame already being decoded.
  void _request(_Want want) {
    if (_decoding != null) {
      _queued = want;
      return;
    }
    if (_shown?.samePicture(want) ?? false) {
      _deliver(want);
      return;
    }
    _decoding = want;
    _queued = null;
    decoder(_parts[want.part]!.jpeg(want.index)).then(
      (decoded) => _decoded(want, decoded),
      onError: (Object e, StackTrace s) {
        _decoding = null;
        FlutterError.reportError(FlutterErrorDetails(exception: e, stack: s, library: 'simulated camera'));
      },
    );
  }

  void _decoded(_Want want, DecodedFrame? decoded) {
    _decoding = null;
    if (_disposed) {
      decoded?.image?.dispose();
      return;
    }
    if (decoded != null) {
      _bgra = decoded.bgra;
      _shown = want;
      final previous = current.value?.image;
      current.value = SimulatedFrame(want.part, want.index, decoded.image);
      previous?.dispose();
      _deliver(want);
    }
    final next = _queued;
    _queued = null;
    if (next != null) _request(next);
  }

  /// Sends the frame on show to whoever listens, once per frame of the
  /// scene, stamped with its moment in the scene (never ahead of the clock,
  /// never before the last frame sent).
  void _deliver(_Want want) {
    final frames = _frames;
    final bgra = _bgra;
    if (frames == null || !frames.hasListener || bgra == null) return;
    if (_delivered?.sameMoment(want) ?? false) return;
    _delivered = want;
    final now = _now();
    var stamp = want.at < now ? want.at : now;
    if (stamp < _lastStamp) stamp = _lastStamp;
    _lastStamp = stamp;
    frames.add(CameraFrame(
      width: width,
      height: height,
      format: FrameFormat.bgra8888,
      planes: [FramePlane(bytes: bgra, bytesPerRow: width * 4, bytesPerPixel: 4)],
      timestamp: stamp,
    ));
  }

  @override
  Stream<CameraFrame> frames() => (_frames ??= StreamController<CameraFrame>.broadcast()).stream;

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _timer?.cancel();
    current.value?.image?.dispose();
    await _frames?.close();
  }
}

enum _Cue { placeKnife, removeKnife, go, reset }

/// A frame wanted: which picture ([part], [index]), which moment of the
/// scene ([serial]: the part's start; [frame]: frames since then, counting
/// on through loops), and when that moment was ([at]).
class _Want {
  const _Want(this.part, this.index, this.serial, this.frame, this.at);

  final ScenePart part;
  final int index;
  final int serial;
  final int frame;
  final Duration at;

  bool samePicture(_Want o) => part == o.part && index == o.index;
  bool sameMoment(_Want o) => serial == o.serial && frame == o.frame;
}
