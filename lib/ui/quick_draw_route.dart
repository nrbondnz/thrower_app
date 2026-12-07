import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../camera/simulated_scene.dart';
import '../providers.dart';
import 'app_shell.dart';
import 'live_quick_draw_screen.dart';
import 'simulation_scene_picker.dart';

/// Opens the live Quick draw (Home → Quick draw). In Simulation
/// ([simulationOnProvider]) the list of scenes comes first, and the one
/// chosen is what the Quick draw camera plays; Back from the list opens
/// nothing. The screen itself is the same either way.
Future<void> openLiveQuickDraw(BuildContext context, WidgetRef ref) async {
  if (ref.read(simulationOnProvider)) {
    final scenes = ref.read(simulationIndexProvider).value?.scenes ?? const [];
    final scene = await Navigator.of(context).push<SimulationSceneInfo>(
      MaterialPageRoute(builder: (_) => SimulationScenePicker(scenes: scenes)),
    );
    if (scene == null || !context.mounted) return;
    ref.read(simulationSceneProvider.notifier).choose(scene);
  }
  await openScreen(context, ref, const LiveQuickDrawScreen());
}
