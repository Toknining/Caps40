import 'package:material_ui/material_ui.dart';

import '../../app/routes.dart';
import '../../services/notification_settings.dart';
import '../../widgets/responsive_content.dart';

/// Settings → Notifications and Sound: whether a new announcement alerts,
/// and with which sound. Tapping a sound plays it.
class NotificationSoundScreen extends StatefulWidget {
  const NotificationSoundScreen({super.key});

  @override
  State<NotificationSoundScreen> createState() =>
      _NotificationSoundScreenState();
}

class _NotificationSoundScreenState extends State<NotificationSoundScreen> {
  static const _title = Color(0xFF20262D);
  static const _muted = Color(0xFF8A969E);
  static const _blue = Color(0xFF0866E8);
  static const _border = Color(0xFFDDE7EC);
  static const _iconBg = Color(0xFFEAF3FC);

  final _settings = NotificationSettings.instance;

  @override
  void initState() {
    super.initState();
    _settings.load();
  }

  void _set(NotificationPrefs next) => _settings.update(next);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: const Color(0xFFF8FAFC),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        foregroundColor: _title,
        title: const Text(
          'Notifications and Sound',
          style: TextStyle(
            color: _title,
            fontSize: 17,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      body: ResponsiveContent(
        maxWidth: 900,
        child: ValueListenableBuilder<NotificationPrefs>(
          valueListenable: _settings.prefs,
          builder: (context, prefs, _) {
            return ListView(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
            children: [
              const Text(
                'Choose how AskUC tells you about a new announcement while '
                'the app is open.',
                style: TextStyle(color: _muted, fontSize: 11, height: 1.4),
              ),
              const SizedBox(height: 16),
              _card([
                _switch(
                  icon: Icons.notifications_active_outlined,
                  title: 'Announcement alerts',
                  subtitle: 'Alert me when a new announcement is posted',
                  value: prefs.alerts,
                  onChanged: (v) => _set(prefs.copyWith(alerts: v)),
                ),
                _divider(),
                _switch(
                  icon: Icons.volume_up_outlined,
                  title: 'Sound',
                  subtitle: 'Play a sound with the alert',
                  value: prefs.sound,
                  enabled: prefs.alerts,
                  onChanged: (v) => _set(prefs.copyWith(sound: v)),
                ),
                _divider(),
                _switch(
                  icon: Icons.vibration,
                  title: 'Vibrate',
                  subtitle: 'Vibrate with the alert',
                  value: prefs.vibrate,
                  enabled: prefs.alerts,
                  onChanged: (v) => _set(prefs.copyWith(vibrate: v)),
                ),
              ]),
              const SizedBox(height: 20),
              const Text(
                'Notification sound',
                style: TextStyle(
                  color: _title,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Tap a sound to hear it and choose it.',
                style: TextStyle(color: _muted, fontSize: 10),
              ),
              const SizedBox(height: 10),
              _card([
                for (final (i, sound) in alertSounds.indexed) ...[
                  if (i > 0) _divider(),
                  _soundRow(
                    sound,
                    selected: sound.id == prefs.soundId,
                    enabled: prefs.alerts && prefs.sound,
                    onTap: () {
                      _set(prefs.copyWith(soundId: sound.id));
                      _settings.play(sound);
                    },
                  ),
                ],
              ]),
              const SizedBox(height: 20),
              _card([
                ListTile(
                  leading: _icon(Icons.campaign_outlined),
                  title: const Text(
                    'View announcements',
                    style: TextStyle(
                      color: _title,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  trailing: const Icon(Icons.chevron_right, color: _muted),
                  onTap: () =>
                      Navigator.pushNamed(context, AppRoutes.announcements),
                ),
              ]),
            ],
            );
          },
        ),
      ),
    );
  }

  Widget _card(List<Widget> children) => Container(
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: _border),
    ),
    clipBehavior: Clip.antiAlias,
    child: Material(
      type: MaterialType.transparency,
      child: Column(children: children),
    ),
  );

  Widget _divider() =>
      const Divider(height: 1, indent: 64, color: Color(0xFFEDF2F5));

  Widget _icon(IconData icon) => Container(
    width: 38,
    height: 38,
    decoration: BoxDecoration(
      color: _iconBg,
      borderRadius: BorderRadius.circular(11),
    ),
    child: Icon(icon, color: _blue, size: 19),
  );

  Widget _switch({
    required IconData icon,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
    bool enabled = true,
  }) {
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: SwitchListTile(
        value: value,
        onChanged: enabled ? onChanged : null,
        activeThumbColor: Colors.white,
        activeTrackColor: _blue,
        secondary: _icon(icon),
        title: Text(
          title,
          style: const TextStyle(
            color: _title,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          subtitle,
          style: const TextStyle(color: _muted, fontSize: 10),
        ),
      ),
    );
  }

  Widget _soundRow(
    AlertSound sound, {
    required bool selected,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: ListTile(
        enabled: enabled,
        onTap: onTap,
        leading: _icon(Icons.music_note_outlined),
        title: Text(
          sound.label,
          style: TextStyle(
            color: selected ? _blue : _title,
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
          ),
        ),
        trailing: selected
            ? const Icon(Icons.check_circle, color: _blue)
            : const Icon(Icons.play_circle_outline, color: _muted),
      ),
    );
  }
}
