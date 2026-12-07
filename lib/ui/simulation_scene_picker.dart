import 'package:flutter/material.dart';

import '../camera/simulated_scene.dart';

/// The list of simulated scenes, shown before the live Quick draw in
/// Simulation (simulation-mode story): each scene's name and what happens
/// in it. Choosing one closes the list with it; Back closes it with none.
class SimulationScenePicker extends StatelessWidget {
  const SimulationScenePicker({super.key, required this.scenes});

  final List<SimulationSceneInfo> scenes;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Choose a scene')),
        body: ListView(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          children: [
            const Padding(
              padding: EdgeInsets.only(bottom: 8, left: 4),
              child: Text('Simulated throwers on two boards, in place of the camera.'),
            ),
            Card(
              child: Column(
                children: [
                  for (final (i, scene) in scenes.indexed) ...[
                    if (i > 0) const Divider(height: 1),
                    ListTile(
                      key: Key('scene-${scene.id}'),
                      leading: const Icon(Icons.movie_outlined),
                      title: Text(scene.name),
                      subtitle: Text(scene.description),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).pop(scene),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      );
}
