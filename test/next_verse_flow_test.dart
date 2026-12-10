import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soledayo_prox/data/bible.dart';
import 'package:soledayo_prox/services/verse_listener.dart';

/// A sermon as the speech engine sends it: phrases growing word by word, then finished.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/path_provider'),
    (call) async => Directory.systemTemp.path,
  );
  late Bible kjv;
  setUpAll(() async => kjv = await Bible.kjv());

  late VerseListener l;
  late List<String> shown; // what went on the screens
  BibleRef? screen;

  setUp(() {
    l = VerseListener();
    shown = [];
    screen = null;
    l.bible = () => kjv;
    l.onScreen = () => screen;
    l.onSuggestion = (v) {
      if (!v.isReference || v.ref.from == null) return;
      screen = v.ref;
      shown.add(v.ref.label);
    };
  });

  void say(String phrase, {bool finish = true}) {
    final w = phrase.split(' ');
    for (var i = 1; i <= w.length; i++) {
      l.handleWords(w.sublist(0, i).join(' '), isFinal: finish && i == w.length);
    }
  }

  test('next verse keeps going, phrase after phrase', () {
    say('turn with me to John chapter 3 verse 16');
    say('now the next verse');
    say('and the next verse');
    say('next verse please');
    say('go back a verse');
    say('previous verse');
    expect(shown, ['John 3:16', 'John 3:17', 'John 3:18', 'John 3:19', 'John 3:18', 'John 3:17']);
  });

  test('several steps in one long phrase, and over the chapter end', () {
    say('John 3:35');
    say('next verse and then the next verse and the next verse', finish: false);
    expect(shown, ['John 3:35', 'John 3:36', 'John 4:1', 'John 4:2']);
    say('previous verse previous verse previous verse');
    expect(shown.last, 'John 3:35');
  });

  test('a phrase cut off without finishing does not swallow the next command', () {
    say('Romans 8:28');
    say('next verse', finish: false); // the engine restarted without a final result
    say('next verse', finish: false);
    expect(shown, ['Romans 8:28', 'Romans 8:29', 'Romans 8:30']);
  });
}
