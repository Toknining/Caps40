import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A sound the app can play for a new announcement, from assets/sounds/.
class AlertSound {
  final String id;
  final String label;
  const AlertSound(this.id, this.label);

  /// Path under assets/, the way audioplayers wants it.
  String get asset => 'sounds/$id.wav';
}

const alertSounds = [
  AlertSound('chime', 'Chime'),
  AlertSound('bell', 'Bell'),
  AlertSound('ding', 'Ding'),
  AlertSound('marimba', 'Marimba'),
  AlertSound('pop', 'Pop'),
];

/// What a student chose under Settings → Notifications and Sound. Saved on
/// the phone, so each phone keeps its own choice.
@immutable
class NotificationPrefs {
  /// Whether a new announcement alerts at all while the app is open.
  final bool alerts;
  final bool sound;
  final String soundId;
  final bool vibrate;

  const NotificationPrefs({
    this.alerts = true,
    this.sound = true,
    this.soundId = 'chime',
    this.vibrate = true,
  });

  AlertSound get alertSound => alertSounds.firstWhere(
    (s) => s.id == soundId,
    orElse: () => alertSounds.first,
  );

  NotificationPrefs copyWith({
    bool? alerts,
    bool? sound,
    String? soundId,
    bool? vibrate,
  }) => NotificationPrefs(
    alerts: alerts ?? this.alerts,
    sound: sound ?? this.sound,
    soundId: soundId ?? this.soundId,
    vibrate: vibrate ?? this.vibrate,
  );
}

/// Loads and saves [NotificationPrefs], and plays the alert.
class NotificationSettings {
  NotificationSettings._();

  static final instance = NotificationSettings._();

  final prefs = ValueNotifier(const NotificationPrefs());
  AudioPlayer? _player;
  bool _loaded = false;

  static const _keys = (
    alerts: 'notify_alerts',
    sound: 'notify_sound',
    soundId: 'notify_sound_id',
    vibrate: 'notify_vibrate',
  );

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final store = await SharedPreferences.getInstance();
      prefs.value = NotificationPrefs(
        alerts: store.getBool(_keys.alerts) ?? true,
        sound: store.getBool(_keys.sound) ?? true,
        soundId: store.getString(_keys.soundId) ?? 'chime',
        vibrate: store.getBool(_keys.vibrate) ?? true,
      );
    } catch (error) {
      debugPrint('Failed to load notification settings: $error');
    }
  }

  Future<void> update(NotificationPrefs next) async {
    prefs.value = next;
    try {
      final store = await SharedPreferences.getInstance();
      await store.setBool(_keys.alerts, next.alerts);
      await store.setBool(_keys.sound, next.sound);
      await store.setString(_keys.soundId, next.soundId);
      await store.setBool(_keys.vibrate, next.vibrate);
    } catch (error) {
      debugPrint('Failed to save notification settings: $error');
    }
  }

  /// Plays [sound], e.g. to preview it in Settings.
  Future<void> play(AlertSound sound) async {
    try {
      final player = _player ??= AudioPlayer();
      await player.stop();
      await player.play(AssetSource(sound.asset));
    } catch (error) {
      debugPrint('Failed to play ${sound.asset}: $error');
    }
  }

  /// The alert for a new announcement, as the student set it up. Returns
  /// false when alerts are off.
  Future<bool> alert() async {
    final p = prefs.value;
    if (!p.alerts) return false;
    if (p.vibrate) await HapticFeedback.heavyImpact();
    if (p.sound) await play(p.alertSound);
    return true;
  }
}
