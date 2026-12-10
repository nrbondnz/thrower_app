import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../vision/learned_scorer.dart';
import '../vision/learned_scorer_check.dart';
import '../vision/tflite_cut_networks.dart';

/// Setup → Learned scorer check (test builds with `assets/learned/`, the
/// beta flavor; learned scoring story, Task 1). Runs the learned scorer's
/// networks on the phone, on bundled simulated throws, and shows whether the
/// phone's cut matches the PC's and how long it takes, on the CPU or the GPU.
class LearnedScorerCheckScreen extends StatefulWidget {
  const LearnedScorerCheckScreen({super.key});

  @override
  State<LearnedScorerCheckScreen> createState() => _LearnedScorerCheckScreenState();
}

class _LearnedScorerCheckScreenState extends State<LearnedScorerCheckScreen> {
  final _results = <LearnedCheckResult>[];
  String? _running;
  String? _error;

  Future<void> _run({required bool gpu}) async {
    setState(() {
      _running = gpu ? 'GPU' : 'CPU';
      _error = null;
      _results.clear();
    });
    try {
      for (final model in await loadLearnedCheckModels(rootBundle)) {
        final result = await runLearnedCheckOnIsolate(model, gpu: gpu);
        if (!mounted) return;
        setState(() => _results.add(result));
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _running = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = _running != null;
    return Scaffold(
      appBar: AppBar(title: const Text('Learned scorer check')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text('Scores bundled simulated throws with the learned scorer on this phone, and checks '
                'the phone finds the same cut as the PC (within ${learnedCheckTolerancePx}px).'),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    key: const Key('learnedCheckCpu'),
                    onPressed: busy ? null : () => _run(gpu: false),
                    child: const Text('Run on the CPU'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.tonal(
                    key: const Key('learnedCheckGpu'),
                    onPressed: busy ? null : () => _run(gpu: true),
                    child: const Text('Run on the GPU'),
                  ),
                ),
              ],
            ),
            if (busy) ...[
              const SizedBox(height: 16),
              Row(children: [
                const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                const SizedBox(width: 12),
                Text('Running on the $_running…'),
              ]),
            ],
            if (_error != null) ...[
              const SizedBox(height: 16),
              Text('Failed: $_error', style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            for (final r in _results) _ResultCard(r),
          ],
        ),
      ),
    );
  }
}

class _ResultCard extends StatelessWidget {
  const _ResultCard(this.result);

  final LearnedCheckResult result;

  @override
  Widget build(BuildContext context) {
    final r = result;
    final ok = r.allMatch;
    final colour = ok ? Colors.green.shade700 : Theme.of(context).colorScheme.error;
    final times = r.throws.map((t) => t.totalMs).toList();
    final later = times.length > 1 ? times.sublist(1) : times;
    final typical = later.isEmpty ? 0 : later.reduce((a, b) => a + b) ~/ later.length;
    return Card(
      margin: const EdgeInsets.only(top: 16),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${r.model}: ${ok ? 'matches the PC' : 'DIFFERENT from the PC'}',
                key: Key('learnedCheckResult_${r.model}'),
                style: Theme.of(context).textTheme.titleMedium?.copyWith(color: colour)),
            Text('${r.backend}; loaded in ${r.loadMs} ms; about $typical ms a throw'),
            const SizedBox(height: 8),
            for (final t in r.throws)
              Text('${t.set} ${t.file}: ${t.totalMs} ms, '
                  '${t.differencePx.toStringAsFixed(3)} px from the PC ${t.matches ? '✓' : '✗'}'),
          ],
        ),
      ),
    );
  }
}

/// Runs the check on its own isolate: the networks take a while, and a GPU
/// delegate must stay on the thread that made it. Top-level, so the closure
/// sent to the isolate can't capture a widget's State.
Future<LearnedCheckResult> runLearnedCheckOnIsolate(LearnedCheckModel model, {required bool gpu}) =>
    Isolate.run(() async {
      final clock = Stopwatch()..start();
      final networks = TfliteCutNetworks.fromBuffers(model.a, model.b, gpu: gpu);
      final loadMs = clock.elapsedMilliseconds;
      try {
        return await runLearnedCheck(model, networks, backend: networks.backend, loadMs: loadMs);
      } finally {
        networks.close();
      }
    });

/// The bundled check models (`assets/learned/<model>/`): the 4K model first.
Future<List<LearnedCheckModel>> loadLearnedCheckModels(AssetBundle bundle) async {
  final manifest = await AssetManifest.loadFromAssetBundle(bundle);
  final assets = manifest.listAssets().where((a) => a.startsWith('assets/learned/')).toList();
  final models = <LearnedCheckModel>[];
  final names = {
    for (final a in assets)
      if (a.endsWith('/meta.json')) a.split('/')[2],
  }.toList()
    ..sort((a, b) => b.compareTo(a)); // r12c (4K) before r11b_f (1080p)
  for (final name in names) {
    final dir = 'assets/learned/$name';
    final info = LearnedModelInfo.fromJson(jsonDecode(await bundle.loadString('$dir/meta.json')) as Map<String, dynamic>);
    final throws = <LearnedCheckThrow>[];
    final sets = {
      for (final a in assets)
        if (a.startsWith('$dir/check/') && a.endsWith('/check.json')) a.split('/')[4],
    }.toList()
      ..sort();
    for (final set in sets) {
      final setDir = '$dir/check/$set';
      throws.addAll(await learnedCheckThrows(set, await bundle.loadString('$setDir/check.json'),
          (file) async => (await bundle.load('$setDir/$file')).buffer.asUint8List()));
    }
    models.add(LearnedCheckModel(
      info: info,
      a: (await bundle.load('$dir/A.tflite')).buffer.asUint8List(),
      b: (await bundle.load('$dir/B.tflite')).buffer.asUint8List(),
      throws: throws,
    ));
  }
  return models;
}
