import 'dart:io';
import 'dart:typed_data';

import 'package:tflite_flutter/tflite_flutter.dart';

import 'learned_scorer.dart';

/// The learned scorer's networks on TensorFlow Lite (learned scoring story,
/// Task 1). Runs on the calling isolate, so make it on the isolate that
/// scores: a GPU delegate belongs to the thread that made it.
class TfliteCutNetworks implements CutNetworks {
  TfliteCutNetworks._(this._a, this._b, this.backend, this._delegates);

  /// From the `.tflite` files' bytes (`assets/learned/<model>/A.tflite`,
  /// `B.tflite`). [gpu]: try the phone's GPU (Metal on the iPhone, OpenGL
  /// or OpenCL on Android); if it won't take the networks, the CPU.
  static TfliteCutNetworks fromBuffers(Uint8List a, Uint8List b, {bool gpu = false}) {
    if (gpu) {
      final delegates = <Delegate>[];
      try {
        Interpreter make(Uint8List bytes) {
          final delegate = Platform.isIOS ? GpuDelegate() : GpuDelegateV2();
          delegates.add(delegate);
          return Interpreter.fromBuffer(bytes, options: InterpreterOptions()..addDelegate(delegate))..allocateTensors();
        }

        return TfliteCutNetworks._(make(a), make(b), 'GPU', delegates);
      } on Object {
        for (final d in delegates) {
          d.delete();
        }
        // Falls through to the CPU.
      }
    }
    Interpreter make(Uint8List bytes) =>
        Interpreter.fromBuffer(bytes, options: InterpreterOptions()..threads = 4)..allocateTensors();
    return TfliteCutNetworks._(make(a), make(b), 'CPU, 4 threads', const []);
  }

  final Interpreter _a;
  final Interpreter _b;
  final List<Delegate> _delegates;

  /// What ran the networks: `GPU` or `CPU, 4 threads`.
  final String backend;

  @override
  Future<Float32List> runA(Float32List input) async => _run(_a, input);

  @override
  Future<Float32List> runB(Float32List input) async => _run(_b, input);

  /// Raw bytes in and out: no nested lists (a 4K window batch is 2.6 million floats).
  static Float32List _run(Interpreter interpreter, Float32List input) {
    interpreter.getInputTensor(0).setTo(input.buffer.asUint8List(input.offsetInBytes, input.lengthInBytes));
    interpreter.invoke();
    final bytes = Uint8List.fromList(interpreter.getOutputTensor(0).data);
    return bytes.buffer.asFloat32List();
  }

  void close() {
    _a.close();
    _b.close();
    for (final d in _delegates) {
      d.delete();
    }
  }
}
