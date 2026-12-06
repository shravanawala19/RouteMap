import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

/// Offline-capable Text-to-Speech voice guidance for turn cues, custom
/// landmark notes, and off-route recovery instructions.
class VoiceGuidanceService {
  VoiceGuidanceService() {
    _init();
  }

  final FlutterTts _tts = FlutterTts();
  bool _ready = false;
  String? _lastSpoken;
  DateTime _lastSpokenAt = DateTime.fromMillisecondsSinceEpoch(0);

  Future<void> _init() async {
    if (kIsWeb) return;
    try {
      await _tts.setLanguage('en-US');
      await _tts.setSpeechRate(0.5);
      await _tts.setPitch(1.0);
      _ready = true;
    } catch (_) {
      _ready = false;
    }
  }

  Future<void> speak(String text, {bool force = false}) async {
    if (!_ready || text.trim().isEmpty) return;
    final now = DateTime.now();
    if (!force &&
        _lastSpoken == text &&
        now.difference(_lastSpokenAt) < const Duration(seconds: 12)) {
      return;
    }
    _lastSpoken = text;
    _lastSpokenAt = now;
    try {
      await _tts.stop();
      await _tts.speak(text);
    } catch (_) {
      // Ignore TTS engine errors on headless/test devices
    }
  }

  Future<void> stop() async {
    if (!_ready) return;
    try {
      await _tts.stop();
    } catch (_) {}
  }
}
