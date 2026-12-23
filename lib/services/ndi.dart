import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

/// NDI® output: sends video frames to vMix, OBS (DistroAV), Qudroid Video Mixer and other NDI receivers.
///
/// Uses the NDI runtime already on the computer (NDI Tools, or the NDI runtime / SDK), loaded at run time,
/// so SoleXpro works the same without it: [NdiSender.available] is then false and [NdiSender.problem] says why.
/// NDI® is a registered trademark of Vizrt NDI AB.

final class _SendCreate extends Struct {
  external Pointer<Utf8> name;
  external Pointer<Utf8> groups;
  @Bool()
  external bool clockVideo;
  @Bool()
  external bool clockAudio;
}

final class _VideoFrame extends Struct {
  @Int32()
  external int xres;
  @Int32()
  external int yres;
  @Uint32()
  external int fourCC;
  @Int32()
  external int frameRateN;
  @Int32()
  external int frameRateD;
  @Float()
  external double aspect;
  @Int32()
  external int frameFormat;
  @Int64()
  external int timecode;
  external Pointer<Uint8> data;
  @Int32()
  external int lineStride;
  external Pointer<Utf8> metadata;
  @Int64()
  external int timestamp;
}

typedef _InitC = Bool Function();
typedef _InitD = bool Function();
typedef _CreateC = Pointer<Void> Function(Pointer<_SendCreate>);
typedef _CreateD = Pointer<Void> Function(Pointer<_SendCreate>);
typedef _SendVideoC = Void Function(Pointer<Void>, Pointer<_VideoFrame>);
typedef _SendVideoD = void Function(Pointer<Void>, Pointer<_VideoFrame>);
typedef _DestroyC = Void Function(Pointer<Void>);
typedef _DestroyD = void Function(Pointer<Void>);
typedef _ConnectionsC = Int32 Function(Pointer<Void>, Uint32);
typedef _ConnectionsD = int Function(Pointer<Void>, int);

class _Ndi {
  _Ndi(this.lib, this.path)
      : create = lib.lookupFunction<_CreateC, _CreateD>('NDIlib_send_create'),
        sendAsync = lib.lookupFunction<_SendVideoC, _SendVideoD>('NDIlib_send_send_video_async_v2'),
        destroy = lib.lookupFunction<_DestroyC, _DestroyD>('NDIlib_send_destroy'),
        connections = lib.lookupFunction<_ConnectionsC, _ConnectionsD>('NDIlib_send_get_no_connections');

  final DynamicLibrary lib;
  final String path;
  final _CreateD create;
  final _SendVideoD sendAsync;
  final _DestroyD destroy;
  final _ConnectionsD connections;
}

/// One NDI source on the network, such as "STUDIO-MAC (SoleXpro Main)".
class NdiSender {
  NdiSender._(this._ndi, this._handle, this.name);

  final _Ndi _ndi;
  Pointer<Void> _handle;
  final String name;

  // Two frame buffers: NDI reads one in the background while the next frame is written into the other.
  final List<Pointer<Uint8>> _buf = [nullptr, nullptr];
  int _bufSize = 0;
  int _next = 0;
  final Pointer<_VideoFrame> _frame = calloc<_VideoFrame>();

  static _Ndi? _lib;
  static String? _problem;

  /// Where SoleXpro looks for the NDI runtime, in order.
  static List<String> get searchPaths => [
        if ((Platform.environment['NDI_RUNTIME_DIR_V6'] ?? '').isNotEmpty) '${Platform.environment['NDI_RUNTIME_DIR_V6']}/libndi.dylib',
        if ((Platform.environment['NDI_RUNTIME_DIR_V5'] ?? '').isNotEmpty) '${Platform.environment['NDI_RUNTIME_DIR_V5']}/libndi.dylib',
        '/usr/local/lib/libndi.dylib',
        '/Library/NDI SDK for Apple/lib/macOS/libndi.dylib',
        '/Library/NDI 6 SDK/lib/macOS/libndi.dylib',
        // NDI Tools apps carry the runtime too.
        '/Applications/NDI Scan Converter.app/Contents/Frameworks/libndi.dylib',
        '/Applications/NDI Video Monitor.app/Contents/Frameworks/libndi_advanced.dylib',
        '/Applications/NDI Test Patterns.app/Contents/Frameworks/libndi_advanced.dylib',
        '/Applications/NDI Discovery.app/Contents/Frameworks/libndi_advanced.dylib',
      ];

  static _Ndi? _load() {
    if (_lib != null || _problem != null) return _lib;
    if (!Platform.isMacOS) {
      _problem = 'NDI output is available on macOS';
      return null;
    }
    for (final p in searchPaths) {
      if (!File(p).existsSync()) continue;
      try {
        final lib = DynamicLibrary.open(p);
        final init = lib.lookupFunction<_InitC, _InitD>('NDIlib_initialize');
        if (!init()) {
          _problem = 'NDI could not start on this computer (its processor is not supported)';
          return null;
        }
        stdout.writeln('NDI runtime: $p');
        return _lib = _Ndi(lib, p);
      } catch (e) {
        stdout.writeln('NDI runtime at $p could not be loaded: $e');
      }
    }
    _problem = 'NDI is not installed: install the free NDI Tools from ndi.video/tools';
    return null;
  }

  static bool get available => _load() != null;

  /// Why NDI is not available ('' when it is).
  static String get problem {
    _load();
    return _problem ?? '';
  }

  /// The runtime in use.
  static String get runtimePath => _load()?.path ?? '';

  /// Starts sending as [name]; null when NDI is not available.
  static NdiSender? create(String name) {
    final ndi = _load();
    if (ndi == null) return null;
    final settings = calloc<_SendCreate>();
    final n = name.toNativeUtf8();
    try {
      settings.ref
        ..name = n
        ..groups = nullptr
        ..clockVideo = false // the output window paces the frames itself
        ..clockAudio = false;
      final h = ndi.create(settings);
      if (h == nullptr) return null;
      return NdiSender._(ndi, h, name);
    } finally {
      calloc.free(n);
      calloc.free(settings);
    }
  }

  /// How many receivers (vMix, OBS, Qudroid, ...) are watching.
  int get connections => _handle == nullptr ? 0 : _ndi.connections(_handle, 0);

  /// Sends one frame of RGBA pixels (straight, not premultiplied alpha), [width] × [height].
  void send(ByteData rgba, int width, int height, {int fpsN = 30, int fpsD = 1}) {
    if (_handle == nullptr) return;
    final size = width * height * 4;
    if (rgba.lengthInBytes < size) return;
    if (_bufSize != size) {
      // Nothing may still be reading the old buffers.
      _ndi.sendAsync(_handle, nullptr);
      for (var i = 0; i < 2; i++) {
        if (_buf[i] != nullptr) malloc.free(_buf[i]);
        _buf[i] = malloc<Uint8>(size);
      }
      _bufSize = size;
    }
    final dst = _buf[_next];
    _next = 1 - _next;
    dst.asTypedList(size).setAll(0, rgba.buffer.asUint8List(rgba.offsetInBytes, size));
    _frame.ref
      ..xres = width
      ..yres = height
      ..fourCC = 0x41424752 // 'RGBA'
      ..frameRateN = fpsN
      ..frameRateD = fpsD
      ..aspect = width / height
      ..frameFormat = 1 // progressive
      ..timecode = 0x7fffffffffffffff // NDI makes the timecode
      ..data = dst
      ..lineStride = width * 4
      ..metadata = nullptr
      ..timestamp = 0;
    _ndi.sendAsync(_handle, _frame);
  }

  /// Sends the last frame again (a still slide keeps receivers from timing out).
  void repeat() {
    if (_handle == nullptr || _bufSize == 0) return;
    // The last frame sent is in the other buffer; send it from the free one so it is never written while read.
    final last = _buf[1 - _next];
    final dst = _buf[_next];
    _next = 1 - _next;
    dst.asTypedList(_bufSize).setAll(0, last.asTypedList(_bufSize));
    _frame.ref.data = dst;
    _ndi.sendAsync(_handle, _frame);
  }

  void dispose() {
    if (_handle == nullptr) return;
    _ndi.destroy(_handle); // waits for the frame in flight
    _handle = nullptr;
    for (final b in _buf) {
      if (b != nullptr) malloc.free(b);
    }
    calloc.free(_frame);
  }
}
