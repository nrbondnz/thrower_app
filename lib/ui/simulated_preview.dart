import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../camera/simulated_camera.dart';

/// A simulated scene's current frame, scaled to fit, with [child] drawn
/// exactly over it (like `CameraPreview`'s child), and a label saying it is
/// a simulation (simulation-mode story).
class SimulatedPreview extends StatefulWidget {
  const SimulatedPreview({super.key, required this.camera, this.child});

  final SimulatedCamera camera;
  final Widget? child;

  @override
  State<SimulatedPreview> createState() => _SimulatedPreviewState();
}

class _SimulatedPreviewState extends State<SimulatedPreview> {
  ui.Image? _image;
  SimulatedFrame? _shown;

  @override
  void initState() {
    super.initState();
    widget.camera.current.addListener(_update);
    _update();
  }

  @override
  void didUpdateWidget(SimulatedPreview old) {
    super.didUpdateWidget(old);
    if (old.camera != widget.camera) {
      old.camera.current.removeListener(_update);
      widget.camera.current.addListener(_update);
      _update();
    }
  }

  @override
  void dispose() {
    widget.camera.current.removeListener(_update);
    _image?.dispose();
    super.dispose();
  }

  /// Shows the camera's decoded frame. The camera disposes its image when the
  /// next frame arrives, so this keeps its own clone.
  void _update() {
    final frame = widget.camera.current.value;
    if (frame == null || identical(frame, _shown)) return;
    _shown = frame;
    final image = frame.image?.clone();
    setState(() {
      _image?.dispose();
      _image = image;
    });
  }

  @override
  Widget build(BuildContext context) {
    final camera = widget.camera;
    return AspectRatio(
      aspectRatio: camera.width / camera.height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          RawImage(image: _image, fit: BoxFit.fill, filterQuality: FilterQuality.medium),
          ?widget.child,
          Positioned(
            right: 8,
            bottom: 8,
            child: Container(
              color: Colors.black54,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: Text(
                'Simulation · ${camera.name} · ${camera.scene.sun}',
                key: const Key('simulationLabel'),
                style: const TextStyle(color: Colors.white, fontSize: 12),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
