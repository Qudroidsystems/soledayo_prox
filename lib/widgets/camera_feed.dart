import 'dart:async';
import 'dart:io';

import 'package:camera_macos/camera_macos.dart';
import 'package:flutter/material.dart';
import '../services/crash_log.dart';

/// A camera or capture card the Mac sees (FaceTime camera, USB camera, Blackmagic / Elgato capture).
class CameraSource {
  const CameraSource(this.id, this.name);

  final String id;
  final String name;
}

/// Live cameras for this window. macOS gives each window one camera session, so every camera zone
/// and camera background in a window shares it: asking for a different camera switches them all.
class CameraHub extends ChangeNotifier {
  CameraHub._();

  static final CameraHub instance = CameraHub._();

  static bool get supported => Platform.isMacOS;

  /// The camera running now ('' = the Mac's default camera).
  String? device;
  int? textureId;
  Size size = const Size(1920, 1080);
  String error = '';
  bool starting = false;

  /// Cameras and capture cards on this Mac.
  static Future<List<CameraSource>> list() async {
    if (!supported) return const [];
    try {
      final devices = await CameraMacOS.instance.listDevices(deviceType: CameraMacOSDeviceType.video);
      return [for (final d in devices) CameraSource(d.deviceId, (d.localizedName ?? '').isEmpty ? 'Camera' : d.localizedName!)];
    } catch (_) {
      return const [];
    }
  }

  /// Starts [id] if another camera (or none) is running.
  Future<void> want(String id) async {
    if (!supported) return;
    if (device == id && (textureId != null || starting)) return;
    device = id;
    starting = true;
    error = '';
    notifyListeners();
    try {
      CrashLog.note('Camera start');
      final args = await CameraMacOS.instance.initialize(
        deviceId: id.isEmpty ? null : id,
        cameraMacOSMode: CameraMacOSMode.video,
        enableAudio: false,
        isVideoMirrored: false,
        resolution: PictureResolution.max,
      );
      if (device != id) return; // another camera was asked for meanwhile
      textureId = args?.textureId;
      if (args != null && args.size.width > 0 && args.size.height > 0) size = args.size;
      if (textureId == null) error = 'The camera did not start';
    } catch (e) {
      if (device == id) {
        textureId = null;
        error = '$e'.contains('ermission') || '$e'.contains('uthoriz')
            ? 'Allow the camera: System Settings › Privacy & Security › Camera'
            : 'The camera did not start: $e';
      }
    }
    starting = false;
    notifyListeners();
  }
}

/// A live camera filling its box ([fit]); a placeholder in thumbnails and where cameras are not supported.
class CameraFeed extends StatefulWidget {
  const CameraFeed({super.key, required this.device, this.name = 'Camera', this.fit = BoxFit.cover, this.mirror = false, this.thumbnail = false});

  /// Camera id ('' = the Mac's default camera).
  final String device;
  final String name;
  final BoxFit fit;
  final bool mirror;
  final bool thumbnail;

  @override
  State<CameraFeed> createState() => _CameraFeedState();
}

class _CameraFeedState extends State<CameraFeed> {
  final hub = CameraHub.instance;

  @override
  void initState() {
    super.initState();
    hub.addListener(_update);
    if (!widget.thumbnail) scheduleMicrotask(() => hub.want(widget.device));
  }

  @override
  void didUpdateWidget(CameraFeed old) {
    super.didUpdateWidget(old);
    if (!widget.thumbnail && (old.device != widget.device || old.thumbnail)) hub.want(widget.device);
  }

  void _update() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    hub.removeListener(_update);
    super.dispose();
  }

  Widget _placeholder(String line) => DecoratedBox(
        decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF2B3440), Color(0xFF11161D)])),
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Padding(
              padding: const EdgeInsets.all(40),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.videocam_outlined, color: Colors.white54, size: 120),
                const SizedBox(height: 16),
                Text(widget.name, style: const TextStyle(color: Colors.white70, fontSize: 48, fontWeight: FontWeight.w600)),
                if (line.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1200),
                    child: Text(line, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white38, fontSize: 32)),
                  ),
                ],
              ]),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (widget.thumbnail) return _placeholder('Live camera');
    if (!CameraHub.supported) return _placeholder('Live cameras work on macOS');
    final id = hub.textureId;
    if (hub.device != widget.device) return _placeholder('Another camera is showing in this window');
    if (id == null) return _placeholder(hub.error.isNotEmpty ? hub.error : 'Starting the camera…');
    Widget tex = SizedBox(width: hub.size.width, height: hub.size.height, child: Texture(textureId: id));
    if (widget.mirror) tex = Transform.flip(flipX: true, child: tex);
    return ClipRect(child: SizedBox.expand(child: FittedBox(fit: widget.fit, child: tex)));
  }
}
