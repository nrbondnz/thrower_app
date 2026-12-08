// PROTOTYPE (reset plan ticket 15; branch prototype/scoring-check only):
// Setup -> Camera: Simulation -> Scoring check. Steps through the
// shadow-entry scenes one throw at a time, scoring each on the phone with
// today's rule or the new one, against the scene's answer key.
import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../scoring_check/scoring_check.dart';
import '../vision/ellipse.dart';

/// The Scoring check's scenes, or null in a build without them (store flavor).
final scoringCheckIndexProvider = FutureProvider<CheckIndex?>((ref) async {
  try {
    final text = await rootBundle.loadString('$scoringCheckRoot/index.json');
    return CheckIndex.fromJson(jsonDecode(text) as Map<String, dynamic>);
  } catch (_) {
    return null;
  }
});

class ScoringCheckScreen extends ConsumerStatefulWidget {
  const ScoringCheckScreen({super.key});

  @override
  ConsumerState<ScoringCheckScreen> createState() => _ScoringCheckScreenState();
}

typedef _Item = ({CheckSet set, CheckThrow t});

/// What the picture shows: the rule's marks on the throw, the throw as the
/// camera saw it, or the empty board before it.
enum ScoringView { processed, camera, board }

extension ScoringViewLabel on ScoringView {
  String get label => switch (this) {
        ScoringView.processed => 'Processed',
        ScoringView.camera => 'Camera',
        ScoringView.board => 'Empty board',
      };

  /// The next view for a tap: processed → camera → empty board → processed.
  ScoringView get next => ScoringView.values[(index + 1) % ScoringView.values.length];
}

/// The nearest failed throw from [from], stepping [dir] (+1 or -1) and
/// wrapping round [count] throws; the current one is checked last. Null
/// when none fails. [fails] may score the throw (it is asked lazily).
Future<int?> findFail(int from, int dir, int count, Future<bool> Function(int) fails) async {
  for (var k = 1; k <= count; k++) {
    final i = ((from + dir * k) % count + count) % count;
    if (await fails(i)) return i;
  }
  return null;
}

/// The view at a tick of the 1.5 s timer: a failed throw alternates between
/// the processed view and the camera picture; a passing one stays processed.
/// A held view (after a tap) stays as it is.
ScoringView autoView(ScoringView now, {required bool failed, required bool held}) {
  if (held) return now;
  if (!failed) return ScoringView.processed;
  return now == ScoringView.processed ? ScoringView.camera : ScoringView.processed;
}

class _Tally {
  int n = 0, exact = 0, high = 0, low = 0, none = 0;
  void add(int? score, int truth) {
    n++;
    if (score == null) {
      none++;
    } else if (score == truth) {
      exact++;
    } else if (score > truth) {
      high++;
    } else {
      low++;
    }
  }

  String pct(int v) => n == 0 ? '-' : '${(100 * v / n).round()}%';
}

class _ScoringCheckScreenState extends ConsumerState<ScoringCheckScreen> {
  ScoringCheckWorker? _worker;
  String _knife = 'all', _sun = 'all', _framing = 'full', _slant = 'all';
  bool _photoReal = false;
  CheckRule _rule = CheckRule.newRule;
  int _pos = 0;
  final _results = <String, ThrowResult>{};
  final _summaries = <String, String>{};
  final _learning = <String, Future<String>>{};
  ui.Image? _image;
  String? _imageKey;
  ui.Image? _before;
  String? _beforeKey;
  ScoringView _view = ScoringView.processed;
  bool _held = false;
  Timer? _flip;
  bool _failed = false;
  int? _seeking; // the direction of a Previous/Next fail being looked for
  bool _noFails = false;
  bool _busy = false;
  Timer? _auto;
  int? _runDone, _runTotal;
  bool _cancelRun = false;
  (_Tally, _Tally)? _runTotals;
  String? _error;

  @override
  void initState() {
    super.initState();
    ScoringCheckWorker.start().then((w) {
      if (!mounted) {
        w.dispose();
        return;
      }
      _worker = w;
      _show();
    });
    _flip = Timer.periodic(const Duration(milliseconds: 1500), (_) {
      if (!mounted) return;
      final v = autoView(_view, failed: _failed, held: _held);
      if (v != _view) setState(() => _view = v);
    });
  }

  @override
  void dispose() {
    _auto?.cancel();
    _flip?.cancel();
    _cancelRun = true;
    _worker?.dispose();
    super.dispose();
  }

  List<_Item> _items(CheckIndex index) => [
        for (final s in index.sets)
          if (s.photoReal == _photoReal &&
              (_knife == 'all' || s.knife == _knife) &&
              (_sun == 'all' || s.sun == _sun) &&
              (_photoReal || s.framing == _framing))
            for (final t in s.throws)
              if (_slant == 'all' || (_slant == 'slanted') == (t.pitchDeg != 0 || t.yawDeg != 0)) (set: s, t: t),
      ];

  String _key(_Item i) => '${i.set.id}/${i.t.index}';

  Future<Uint8List> _bytes(String asset) async => (await rootBundle.load(asset)).buffer.asUint8List();

  Future<void> _ensureLearned(CheckSet s) async {
    if (_summaries.containsKey(s.id)) return;
    final f = _learning[s.id] ??= () async {
      final r = await _worker!.learn(s, await _bytes(s.asset(s.beforeFile)), await _bytes(s.asset(s.calibFile)));
      return r;
    }();
    _summaries[s.id] = await f;
  }

  Future<ThrowResult> _score(_Item i) async {
    final k = _key(i);
    final have = _results[k];
    if (have != null) return have;
    await _ensureLearned(i.set);
    final r = await _worker!.score(i.set, await _bytes(i.set.asset(i.t.file)));
    // The worker keeps a few sets; learn again if it dropped this one.
    return _results[k] = r;
  }

  /// Loads and scores the current throw.
  Future<void> _show() async {
    final index = ref.read(scoringCheckIndexProvider).value;
    if (index == null || _worker == null) return;
    final items = _items(index);
    if (items.isEmpty) return;
    _pos = _pos.clamp(0, items.length - 1);
    final item = items[_pos];
    setState(() => _busy = true);
    try {
      final k = _key(item);
      if (_imageKey != k) {
        final codec = await ui.instantiateImageCodec(await _bytes(item.set.asset(item.t.file)));
        final frame = await codec.getNextFrame();
        _image = frame.image;
        _imageKey = k;
      }
      if (_beforeKey != item.set.id) {
        final codec = await ui.instantiateImageCodec(await _bytes(item.set.asset(item.set.beforeFile)));
        _before = (await codec.getNextFrame()).image;
        _beforeKey = item.set.id;
      }
      try {
        await _score(item);
      } on StateError {
        _summaries.remove(item.set.id);
        _learning.remove(item.set.id);
        await _score(item);
      }
      _error = null;
    } catch (e) {
      _error = '$e';
    }
    if (mounted) setState(() => _busy = false);
  }

  void _step(int by, int count) {
    if (count == 0) return;
    setState(() {
      _pos = (_pos + by) % count;
      _view = ScoringView.processed;
      _held = false;
    });
    _show();
  }

  Future<ThrowResult> _scoreRetry(_Item i) async {
    try {
      return await _score(i);
    } on StateError {
      _summaries.remove(i.set.id);
      _learning.remove(i.set.id);
      return _score(i);
    }
  }

  /// Jumps to the nearest ✗ throw for the current rule, scoring ahead as needed.
  Future<void> _seekFail(int dir, List<_Item> items) async {
    if (_seeking != null || items.isEmpty || _worker == null) return;
    final filter = '$_photoReal/$_knife/$_sun/$_framing/$_slant', rule = _rule;
    setState(() => _seeking = dir);
    int? found;
    try {
      found = await findFail(_pos, dir, items.length, (i) async {
        final r = await _scoreRetry(items[i]);
        return r.of(rule).score != items[i].t.truth;
      });
    } catch (e) {
      _error = '$e';
    }
    if (!mounted) return;
    final same = filter == '$_photoReal/$_knife/$_sun/$_framing/$_slant' && rule == _rule;
    setState(() {
      _seeking = null;
      if (!same) return;
      _noFails = found == null;
      if (found != null) {
        _pos = found;
        _view = ScoringView.processed;
        _held = false;
      }
    });
    if (same && found != null) _show();
  }

  void _toggleAuto(int count) {
    if (_auto != null) {
      setState(() {
        _auto?.cancel();
        _auto = null;
      });
      return;
    }
    setState(() => _auto = Timer.periodic(const Duration(milliseconds: 1500), (_) {
          if (!_busy && _runTotal == null) _step(1, count);
        }));
  }

  Future<void> _runAll(List<_Item> items) async {
    _auto?.cancel();
    _auto = null;
    _cancelRun = false;
    setState(() {
      _runDone = 0;
      _runTotal = items.length;
      _runTotals = null;
    });
    final today = _Tally(), fresh = _Tally();
    for (final i in items) {
      if (_cancelRun || !mounted) break;
      ThrowResult r;
      try {
        r = await _score(i);
      } on StateError {
        _summaries.remove(i.set.id);
        _learning.remove(i.set.id);
        r = await _score(i);
      }
      today.add(r.today.score, i.t.truth);
      fresh.add(r.newRule.score, i.t.truth);
      if (mounted) setState(() => _runDone = _runDone! + 1);
    }
    if (!mounted) return;
    setState(() {
      if (!_cancelRun) _runTotals = (today, fresh);
      _runDone = _runTotal = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final index = ref.watch(scoringCheckIndexProvider).value;
    if (index == null) {
      return Scaffold(appBar: AppBar(title: const Text('Scoring check')), body: const Center(child: Text('Loading the scenes…')));
    }
    final items = _items(index);
    final suns = {
      for (final s in index.sets)
        if (s.photoReal == _photoReal && (_photoReal || s.framing == _framing)) s.sun
    }.toList()..sort();
    final item = items.isEmpty ? null : items[_pos.clamp(0, items.length - 1)];
    final result = item == null ? null : _results[_key(item)];
    final answer = result?.of(_rule);
    _failed = answer != null && item != null && answer.score != item.t.truth;
    final tally = _Tally();
    for (final i in items) {
      final r = _results[_key(i)];
      if (r != null) tally.add(r.of(_rule).score, i.t.truth);
    }
    final running = _runTotal != null;

    return Scaffold(
      appBar: AppBar(title: const Text('Scoring check')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          SegmentedButton<bool>(
            key: const Key('scScenes'),
            segments: const [
              ButtonSegment(value: false, label: Text('Simple scenes')),
              ButtonSegment(value: true, label: Text('Photo-real')),
            ],
            selected: {_photoReal},
            onSelectionChanged: running ? null : (v) => _filter(() => _photoReal = v.single),
          ),
          const SizedBox(height: 4),
          Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            DropdownButton<String>(
              key: const Key('scKnife'),
              value: _knife,
              items: [
                for (final k in const ['all', 'steel', 'cord', 'black'])
                  DropdownMenuItem(value: k, child: Text(k == 'all' ? 'All knives' : knifeName(k))),
              ],
              onChanged: running ? null : (v) => _filter(() => _knife = v!),
            ),
            DropdownButton<String>(
              key: const Key('scSun'),
              value: suns.contains(_sun) ? _sun : 'all',
              items: [
                const DropdownMenuItem(value: 'all', child: Text('All suns')),
                for (final s in suns) DropdownMenuItem(value: s, child: Text('Sun: $s')),
              ],
              onChanged: running ? null : (v) => _filter(() => _sun = v!),
            ),
            if (!_photoReal)
              SegmentedButton<String>(
                key: const Key('scBoard'),
                segments: const [
                  ButtonSegment(value: 'full', label: Text('Full')),
                  ButtonSegment(value: 'small', label: Text('Small')),
                ],
                selected: {_framing},
                onSelectionChanged: running ? null : (v) => _filter(() => _framing = v.single),
              ),
            DropdownButton<String>(
              key: const Key('scSlant'),
              value: _slant,
              items: const [
                DropdownMenuItem(value: 'all', child: Text('All throws')),
                DropdownMenuItem(value: 'straight', child: Text('Straight')),
                DropdownMenuItem(value: 'slanted', child: Text('Slanted')),
              ],
              onChanged: running ? null : (v) => _filter(() => _slant = v!),
            ),
          ]),
          const SizedBox(height: 8),
          SegmentedButton<CheckRule>(
            key: const Key('scRule'),
            segments: const [
              ButtonSegment(value: CheckRule.today, label: Text("Today's rule")),
              ButtonSegment(value: CheckRule.newRule, label: Text('New rule')),
            ],
            selected: {_rule},
            onSelectionChanged: (v) => setState(() {
              _rule = v.single;
              _noFails = false;
            }),
          ),
          const SizedBox(height: 8),
          if (item == null)
            const Padding(padding: EdgeInsets.all(24), child: Text('No throws for this choice.'))
          else ...[
            AspectRatio(
              aspectRatio: 1,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: ColoredBox(
                  color: Colors.black,
                  child: _image == null || _imageKey != _key(item)
                      ? const Center(child: CircularProgressIndicator())
                      : GestureDetector(
                          key: const Key('scPicture'),
                          onTap: () => setState(() {
                            _view = _view.next;
                            _held = true;
                          }),
                          child: Stack(fit: StackFit.expand, children: [
                            CustomPaint(
                              painter: _ThrowPainter(
                                _view == ScoringView.board && _before != null ? _before! : _image!,
                                item,
                                answer,
                                _rule,
                                marks: _view == ScoringView.processed,
                              ),
                            ),
                            Positioned(
                              left: 8,
                              top: 8,
                              child: DecoratedBox(
                                decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(6)),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  child: Text(
                                    '${_view.label} · ${_held ? 'held, tap for the next view' : _failed ? 'switching, tap to hold' : 'tap for the camera'}',
                                    key: const Key('scView'),
                                    style: const TextStyle(color: Colors.white, fontSize: 13),
                                  ),
                                ),
                              ),
                            ),
                          ]),
                        ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              answer == null
                  ? (_busy ? 'Scoring…' : '')
                  : '${answer.score == null ? 'No knife found' : 'Scored ${answer.score}'} · True ${item.t.truth} '
                      '${answer.score == item.t.truth ? '✓' : '✗'}',
              key: const Key('scVerdict'),
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            Text(_caption(item), style: Theme.of(context).textTheme.bodyMedium),
            if (_rule == CheckRule.newRule && answer?.step != null)
              Text(
                'Entry from: ${answer!.step}. Lines: knife pink, shadow yellow.',
                key: const Key('scStep'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            if (item.t.nigelCase != null)
              Text("Nigel's case: ring ${item.t.truth} on the sunny side, ${item.t.nigelCase == 'straight' ? 'straight' : 'slanting toward the sun'}",
                  style: Theme.of(context).textTheme.bodySmall),
            if (_rule == CheckRule.newRule && _summaries[item.set.id] != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(_summaries[item.set.id]!, style: Theme.of(context).textTheme.bodySmall),
              ),
            if (_rule == CheckRule.today)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text("Today's rule: the app's new-shape finder and face-on entry, on the 320-wide frame it streams.",
                    style: Theme.of(context).textTheme.bodySmall),
              ),
            Text('Throw ${_pos.clamp(0, items.length - 1) + 1} of ${items.length}',
                style: Theme.of(context).textTheme.bodySmall),
            if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            const SizedBox(height: 8),
            Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
              _failButton(-1, items, running),
              IconButton.filledTonal(
                  key: const Key('scPrev'),
                  onPressed: running ? null : () => _step(-1, items.length),
                  icon: const Icon(Icons.chevron_left)),
              FilledButton.tonalIcon(
                key: const Key('scAuto'),
                onPressed: running ? null : () => _toggleAuto(items.length),
                icon: Icon(_auto == null ? Icons.play_arrow : Icons.pause),
                label: Text(_auto == null ? 'Auto play' : 'Pause'),
              ),
              IconButton.filledTonal(
                  key: const Key('scNext'),
                  onPressed: running ? null : () => _step(1, items.length),
                  icon: const Icon(Icons.chevron_right)),
              _failButton(1, items, running),
            ]),
            if (_noFails)
              const Center(child: Text('No fails', key: Key('scNoFails'))),
          ],
          const Divider(height: 24),
          Text(
            '${_rule == CheckRule.today ? "Today's rule" : 'New rule'}, scored so far: ${tally.n} of ${items.length}',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          Text('Exact ${tally.pct(tally.exact)} · too high ${tally.pct(tally.high)} · too low ${tally.pct(tally.low)}'
              '${tally.none > 0 ? ' · no knife ${tally.pct(tally.none)}' : ''}', key: const Key('scTally')),
          const SizedBox(height: 8),
          if (running) ...[
            LinearProgressIndicator(value: _runTotal == 0 ? null : _runDone! / _runTotal!),
            Text('Scoring $_runDone of $_runTotal…'),
            TextButton(onPressed: () => _cancelRun = true, child: const Text('Stop')),
          ] else
            OutlinedButton.icon(
              key: const Key('scRunAll'),
              onPressed: items.isEmpty || _worker == null ? null : () => _runAll(items),
              icon: const Icon(Icons.playlist_play),
              label: Text('Run all ${items.length}'),
            ),
          if (_runTotals case (final today, final fresh)) ...[
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Table(
                  key: const Key('scRunTotals'),
                  children: [
                    const TableRow(children: [Text(''), Text("Today's"), Text('New')]),
                    for (final (name, f) in [
                      ('Exact', (_Tally t) => t.pct(t.exact)),
                      ('Too high', (_Tally t) => t.pct(t.high)),
                      ('Too low', (_Tally t) => t.pct(t.low)),
                      ('No knife', (_Tally t) => t.pct(t.none)),
                    ])
                      TableRow(children: [Text(name), Text(f(today)), Text(f(fresh))]),
                    TableRow(children: [const Text('Throws'), Text('${today.n}'), Text('${fresh.n}')]),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            'Simulated scenes from the shadow-entry prototype: the fitted set (the scenes the new rule was tuned on) '
            'and the held-out set (new suns, knife lengths, positions and slants). Both rules run here, on the phone. '
            'White ring: where the blade truly went in. Dot: where the rule put it.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  /// Previous fail / Next fail: a skip arrow with a small red ✗ badge.
  Widget _failButton(int dir, List<_Item> items, bool running) {
    final name = dir < 0 ? 'Previous fail' : 'Next fail';
    final busy = _seeking == dir;
    return Semantics(
      label: name,
      button: true,
      excludeSemantics: true,
      child: IconButton.outlined(
        key: Key(dir < 0 ? 'scPrevFail' : 'scNextFail'),
        tooltip: name,
        onPressed: running || _noFails || _seeking != null || items.isEmpty || _worker == null
            ? null
            : () => _seekFail(dir, items),
        icon: busy
            ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5))
            : Badge(
                backgroundColor: Colors.red,
                padding: EdgeInsets.zero,
                largeSize: 13,
                label: const Icon(Icons.close, size: 11, color: Colors.white),
                child: Icon(dir < 0 ? Icons.skip_previous : Icons.skip_next),
              ),
      ),
    );
  }

  void _filter(VoidCallback change) {
    setState(() {
      change();
      _pos = 0;
      _runTotals = null;
      _noFails = false;
    });
    _show();
  }

  String _caption(_Item i) {
    final t = i.t;
    final slant = t.pitchDeg == 0 && t.yawDeg == 0
        ? 'straight'
        : 'slant ${[if (t.pitchDeg != 0) 'pitch ${t.pitchDeg}°', if (t.yawDeg != 0) 'yaw ${t.yawDeg}°'].join(', ')}';
    if (i.set.photoReal) {
      final board = i.set.boardStyle == 'marks' ? "Mark's board" : 'IKTHOF board';
      return '${knifeName(i.set.knife)} · ${i.set.sun == 'sun' ? 'sun' : 'light ${i.set.sun}'} · $slant · $board · '
          'photo-real, batch ${i.set.json['batch']}';
    }
    return '${knifeName(i.set.knife)} · sun ${i.set.sun} · $slant · ${i.set.framing} board · '
        '${i.set.heldOut ? 'held-out' : 'fitted'} set';
  }
}

class _ThrowPainter extends CustomPainter {
  _ThrowPainter(this.image, this.item, this.answer, this.rule, {this.marks = true});

  final ui.Image image;
  final _Item item;
  final RuleAnswer? answer;
  final CheckRule rule;

  /// False: the picture alone, nothing drawn (the Camera and Empty board views).
  final bool marks;

  @override
  void paint(Canvas canvas, Size size) {
    final b = item.set.board;
    final c = b['centre'] as List, r = b['outerRadii'] as List;
    final half = (r[0] as num).toDouble() * 1.3;
    final cx = (c[0] as num).toDouble(), cy = (c[1] as num).toDouble();
    final src = Rect.fromLTRB(
      (cx - half).clamp(0, image.width.toDouble()),
      (cy - half).clamp(0, image.height.toDouble()),
      (cx + half).clamp(0, image.width.toDouble()),
      (cy + half).clamp(0, image.height.toDouble()),
    );
    final scale = size.width / src.width;
    final dst = Rect.fromLTWH(0, (size.height - src.height * scale) / 2, size.width, src.height * scale);
    canvas.drawImageRect(image, src, dst, Paint()..filterQuality = FilterQuality.medium);
    Offset at(Point2 p) => Offset(dst.left + (p.x - src.left) * scale, dst.top + (p.y - src.top) * scale);
    if (!marks) return;
    final t = at(item.t.entry);
    canvas.drawCircle(t, 9, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..color = Colors.black);
    canvas.drawCircle(t, 9, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = Colors.white);
    canvas.drawCircle(t, 2, Paint()..color = Colors.white);
    if (rule == CheckRule.newRule) {
      void line((Point2, Point2)? l, Color c) {
        if (l == null) return;
        canvas.drawLine(at(l.$1), at(l.$2), Paint()
          ..strokeWidth = 4
          ..strokeCap = StrokeCap.round
          ..color = Colors.black54);
        canvas.drawLine(at(l.$1), at(l.$2), Paint()
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round
          ..color = c);
      }
      line(answer?.shadowLine, Colors.yellowAccent);
      line(answer?.knifeLine, Colors.pinkAccent);
    }
    final e = answer?.entry;
    if (e != null) {
      final p = at(e);
      canvas.drawCircle(p, 6, Paint()..color = Colors.black);
      canvas.drawCircle(p, 4.5, Paint()..color = rule == CheckRule.newRule ? Colors.cyanAccent : Colors.orangeAccent);
    }
  }

  @override
  bool shouldRepaint(_ThrowPainter old) =>
      old.image != image || old.answer != answer || old.rule != rule || old.item.t != item.t || old.marks != marks;
}
