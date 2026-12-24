import 'dart:async';

import 'package:flutter/services.dart';

/// SoleXpro's own speech recognition on a Mac (see SoleSpeech in macos/Runner/MainFlutterWindow.swift).
/// Used instead of the speech_to_text plugin there, whose start-up could close the app.
class MacSpeech {
  static const _channel = MethodChannel('solexpro/speech');
  static const _events = EventChannel('solexpro/speech/events');

  StreamSubscription<dynamic>? _sub;

  /// Phrase so far and whether it is finished.
  void Function(String text, bool isFinal)? onResult;
  void Function(double level)? onLevel;

  /// 'listening' or 'done' (the recogniser stopped: after a pause, an error or its time limit).
  void Function(String status)? onStatus;
  void Function(String message, int code)? onError;

  void _listen() {
    _sub ??= _events.receiveBroadcastStream().listen((e) {
      if (e is! Map) return;
      switch (e['type']) {
        case 'result':
          onResult?.call('${e['text'] ?? ''}', e['final'] == true);
        case 'level':
          onLevel?.call((e['value'] as num?)?.toDouble() ?? 0);
        case 'status':
          onStatus?.call('${e['value']}');
        case 'error':
          onError?.call('${e['message']}', (e['code'] as num?)?.toInt() ?? 0);
      }
    }, onError: (_) {});
  }

  /// Permissions, and 'onDevice' ('true'/'false'): whether this Mac can recognise [locale] offline.
  Future<Map<String, String>> status({String locale = 'en-US'}) async {
    final m = await _channel.invokeMethod<Map>('status', {'locale': locale});
    return {for (final e in (m ?? {}).entries) '${e.key}': '${e.value}'};
  }

  /// Asks for speech recognition and the microphone (the macOS prompts appear the first time).
  Future<bool> authorize() async => await _channel.invokeMethod<bool>('authorize') ?? false;

  /// 'ok', or why listening could not start. [device]: an input's id (from the record package's
  /// list, a Core Audio device UID); empty for the Mac's default input. [gainDb]: louder or quieter.
  /// [words]: words to expect (Bible books, the church's own words).
  Future<String> start({String locale = 'en-US', bool onDevice = false, String device = '', double gainDb = 0, List<String> words = const []}) async {
    _listen();
    return await _channel.invokeMethod<String>('start', {
          'locale': locale,
          'onDevice': onDevice,
          'device': device,
          'gainDb': gainDb,
          'words': words.take(100).toList(),
        }) ??
        'No answer from the speech recogniser.';
  }

  /// Changes the input gain while listening.
  Future<void> setGain(double gainDb) async {
    try {
      await _channel.invokeMethod('gain', {'gainDb': gainDb});
    } catch (_) {}
  }

  Future<void> stop() async {
    try {
      await _channel.invokeMethod('stop');
    } catch (_) {}
  }
}
