import 'package:material_ui/material_ui.dart';

import '../main.dart' show AppColors, confirmDeviceAuth;
import '../models.dart';
import '../health/health_screen.dart' show HealthSettingsScreen;
import '../health/health_state.dart';
import '../native.dart';
import '../sprint/sprint_settings_screen.dart';
import '../sprint/sprint_state.dart';
import '../team/team_screen.dart' show TeamSettingsScreen;
import '../team/team_state.dart';
import '../state.dart';
import '../widgets.dart';
import '../widgets_pin.dart';
import 'sound_picker_screen.dart';

class _Perm {
  final String key;
  final String title;
  final String why;
  final IconData icon;
  final bool critical;
  const _Perm(this.key, this.title, this.why, this.icon, {this.critical = false});
}

const _perms = [
  _Perm('notifications', 'Allow notifications', 'Needed for every alert DayMate shows', Icons.notifications_active_rounded, critical: true),
  _Perm('fullScreen', 'Allow full-screen alert', 'Shows the big alert on the lock screen', Icons.fullscreen_rounded, critical: true),
  _Perm('exactAlarm', 'Allow alarms', 'Rings at the exact minute', Icons.alarm_on_rounded, critical: true),
  _Perm('battery', 'Don\'t limit battery', 'So your phone does not delay alerts', Icons.battery_charging_full_rounded),
  _Perm('overlay', 'Show on top of other apps', 'Shows the alert while you use other apps', Icons.layers_rounded),
  _Perm('dnd', 'Ring in "Do not disturb"', 'Rings even in total silence mode', Icons.do_not_disturb_on_rounded),
];

void _push(BuildContext context, Widget w) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));

/// A link to General settings, for the bottom of each feature's own settings.
class GeneralSettingsLink extends StatelessWidget {
  const GeneralSettingsLink({super.key});

  @override
  Widget build(BuildContext context) => OptionRow(
    icon: Icons.settings_outlined,
    title: 'General settings',
    value: 'Features, name, theme, app lock, backup',
    onTap: () => _push(context, const SettingsScreen()),
  );
}

// ================================================================== General settings

/// General settings: things for the whole app. Each feature (Reminders, Daily Sprint, Teams)
/// has its own settings, opened from here or from the feature itself.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final state = AppState.instance;
  final sprint = SprintState.instance;
  final team = TeamState.instance;
  final health = HealthState.instance;

  Future<void> _toggleLock(bool on) async {
    if (on && !await confirmDeviceAuth()) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('First set a fingerprint, PIN or pattern in your phone settings.', style: TextStyle(fontSize: 14.5))));
      }
      return;
    }
    await state.updateSettings({'appLock': on});
  }

  int get _featuresOn =>
      (state.remindersOn ? 1 : 0) + (sprint.enabled ? 1 : 0) + (team.enabled ? 1 : 0) + (state.assistantOn ? 1 : 0) + (health.enabled ? 1 : 0);

  /// Turns a feature on or off. At least one feature stays on.
  Future<void> _setFeature(String key, bool on) async {
    if (!on && _featuresOn <= 1) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(const SnackBar(content: Text('Keep at least one feature on.')));
      return;
    }
    switch (key) {
      case 'reminders':
        final active = state.reminders.where((r) => r.enabled).length;
        if (!on && active > 0) {
          final ok = await showDialog<bool>(
            context: context,
            builder: (c) => AlertDialog(
              title: const Text('Turn off Reminders?', style: TextStyle(fontSize: 18)),
              content: Text(
                'Your $active reminder${active == 1 ? '' : 's'} will not ring while Reminders is off. '
                'They are kept, and ring again when you turn Reminders back on.',
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Turn off')),
              ],
            ),
          );
          if (ok != true) return;
        }
        await state.setRemindersOn(on);
      case 'sprint':
        await sprint.setEnabled(on);
      case 'health':
        await health.setEnabled(on);
      case 'assistant':
        await state.updateSettings({'assistantOn': on});
      case 'team':
        await team.setEnabled(on);
    }
  }

  Future<void> _editName() async {
    final ctrl = TextEditingController(text: state.setting<String>('userName', ''));
    final name = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Your name', style: TextStyle(fontSize: 18)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(hintText: 'Used in the greeting on Home'),
          onSubmitted: (v) => Navigator.pop(c, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(c, ctrl.text), child: const Text('Save')),
        ],
      ),
    );
    if (name != null) await state.updateSettings({'userName': name.trim()});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final grey = theme.colorScheme.onSurfaceVariant;
    return ListenableBuilder(
      listenable: Listenable.merge([state, sprint, team, health]),
      builder: (context, _) {
        final p = state.permissions;
        final missing = _perms.where((x) => p[x.key] == false).toList();
        final theme0 = state.setting('themeMode', 'system');
        final name = state.setting<String>('userName', '').trim();
        final several = _featuresOn > 1;
        return Scaffold(
          appBar: AppBar(title: const Text('General settings')),
          body: ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              // ---- features ----
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 2),
                child: Text(
                  'Features',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: theme.colorScheme.onSurface),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
                child: Text('Use any of them, alone or together. Each has its own settings.', style: TextStyle(fontSize: 13, color: grey)),
              ),
              _FeatureCard(
                icon: Icons.notifications_active_outlined,
                color: AppColors.accent,
                title: 'Reminders',
                settingsLabel: 'Reminder settings',
                about: 'Repeating reminders with a full-screen alert that rings even in silent mode.',
                on: state.remindersOn,
                onChanged: (v) => _setFeature('reminders', v),
                onSettings: () => _push(context, const ReminderSettingsScreen()),
              ),
              _FeatureCard(
                icon: Icons.assignment_turned_in_outlined,
                color: const Color(0xFF3E63DD),
                title: 'Daily Sprint',
                settingsLabel: 'Daily Sprint settings',
                about: 'Plan small work tasks each morning; every evening it asks which ones got done. Goals, notes, insights.',
                on: sprint.enabled,
                onChanged: (v) => _setFeature('sprint', v),
                onSettings: () => _push(context, const SprintSettingsScreen()),
              ),
              _FeatureCard(
                icon: Icons.forum_outlined,
                color: const Color(0xFFD6409F),
                title: 'Teams summary',
                settingsLabel: 'Teams settings',
                about: 'A short daily summary of your work chats (and email, if your routine adds it), with a morning alert.',
                on: team.enabled,
                onChanged: (v) => _setFeature('team', v),
                onSettings: () => _push(context, const TeamSettingsScreen()),
              ),
              _FeatureCard(
                icon: Icons.monitor_heart_outlined,
                color: const Color(0xFFDC3C3D),
                title: 'Health',
                settingsLabel: 'Health settings',
                about: 'Blood pressure and pulse, morning and night, with trend charts and a PDF report for your doctor.',
                on: health.enabled,
                onChanged: (v) => _setFeature('health', v),
                onSettings: () => _push(context, const HealthSettingsScreen()),
              ),
              _FeatureCard(
                icon: Icons.assistant_outlined,
                color: const Color(0xFF8E44AD),
                title: 'Assistant',
                settingsLabel: 'How the assistant works',
                about: 'Ask by voice or text about your day, add reminders, tasks and notes, set alarms and timers. Runs on this phone.',
                on: state.assistantOn,
                onChanged: (v) => _setFeature('assistant', v),
                onSettings: () => showDialog<void>(
                  context: context,
                  builder: (c) => AlertDialog(
                    title: const Text('Assistant', style: TextStyle(fontSize: 18)),
                    content: const Text(
                      'Speech is turned into text by your phone\'s speech recognition (offline when the phone supports it). '
                      'Common requests are understood by DayMate\'s own rules. Other questions use Gemini Nano on the phone when '
                      'Android offers it. Answers use only your DayMate data, and nothing is sent anywhere. '
                      'The conversation is cleared when you close the app.',
                      style: TextStyle(height: 1.45),
                    ),
                    actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
                  ),
                ),
              ),

              // ---- you ----
              const GroupGap(title: 'You'),
              OptionRow(icon: Icons.waving_hand_outlined, title: 'Your name', value: name.isEmpty ? 'Not set · used in the greeting' : name, onTap: _editName),

              // ---- alerts ----
              GroupGap(title: missing.isEmpty ? 'Alerts' : 'Alerts · ${missing.length} to allow'),
              if (missing.isEmpty) const OptionRow(icon: Icons.verified_rounded, title: 'Alerts can reach you', value: 'All permissions are allowed.'),
              for (final x in missing)
                OptionRow(
                  icon: x.icon,
                  color: x.critical ? AppColors.red : null,
                  title: x.title,
                  value: x.why,
                  trailing: FilledButton(
                    style: FilledButton.styleFrom(minimumSize: const Size(72, 36), padding: const EdgeInsets.symmetric(horizontal: 14)),
                    onPressed: () async {
                      await Native.requestPermission(x.key);
                      await state.refreshPermissions();
                    },
                    child: const Text('Allow'),
                  ),
                  onTap: () async {
                    await Native.requestPermission(x.key);
                    await state.refreshPermissions();
                  },
                ),

              // ---- display ----
              const GroupGap(title: 'Display'),
              OptionRow(
                icon: Icons.brightness_6_rounded,
                title: 'Theme',
                value: switch (theme0) {
                  'light' => 'Light',
                  'dark' => 'Dark',
                  _ => 'Same as phone',
                },
                onTap: () async {
                  final v = await chooseOne<String>(
                    context,
                    title: 'Theme',
                    options: const [('system', 'Same as phone'), ('light', 'Light'), ('dark', 'Dark')],
                    current: theme0,
                  );
                  if (v != null) await state.updateSettings({'themeMode': v});
                },
              ),
              _switch(Icons.format_size_rounded, 'Bigger text', 'Easier to read', 'largeText', false),
              if (several)
                OptionRow(
                  icon: Icons.open_in_new_rounded,
                  title: 'Open app on',
                  value: switch (state.setting('startTab', 'home')) {
                    'reminders' => 'Reminders',
                    'sprint' => 'Daily Sprint',
                    'team' => 'Teams summary',
                    'assistant' => 'Assistant',
                    'health' => 'Health',
                    'last' => 'The screen I used last',
                    _ => 'Home',
                  },
                  onTap: () async {
                    final v = await chooseOne<String>(
                      context,
                      title: 'Open app on',
                      options: [
                        ('home', 'Home'),
                        if (state.remindersOn) ('reminders', 'Reminders'),
                        if (sprint.enabled) ('sprint', 'Daily Sprint'),
                        if (team.enabled) ('team', 'Teams summary'),
                        if (health.enabled) ('health', 'Health'),
                        if (state.assistantOn) ('assistant', 'Assistant'),
                        ('last', 'The screen I used last'),
                      ],
                      current: state.setting('startTab', 'home'),
                    );
                    if (v != null) await state.updateSettings({'startTab': v});
                  },
                ),
              OptionRow(
                icon: Icons.widgets_outlined,
                title: 'Home screen widget',
                value: 'Your day at a glance on the phone\'s home screen',
                onTap: () => addHomeWidget(context),
              ),

              // ---- privacy ----
              const GroupGap(title: 'Privacy'),
              _switchRaw(
                Icons.fingerprint_rounded,
                'Lock with fingerprint',
                'Ask for fingerprint or phone PIN to open',
                state.setting('appLock', false),
                _toggleLock,
              ),
              OptionRow(
                icon: Icons.lock_outline_rounded,
                title: 'Saved only on this phone',
                value: team.enabled
                    ? 'Your data stays here. Only Teams summaries are downloaded, from your own endpoint.'
                    : 'Your data stays here. Nothing is sent anywhere.',
              ),

              // ---- backup ----
              const GroupGap(title: 'Backup'),
              OptionRow(
                icon: Icons.save_alt_rounded,
                title: 'Back up to a file',
                value: 'Saves everything in DayMate to your phone storage',
                onTap: () async {
                  final r = await Native.backup();
                  if (!context.mounted || r == 'cancelled') return;
                  ScaffoldMessenger.of(context)
                      .showSnackBar(SnackBar(content: Text(r == 'saved' ? 'Backup saved. Keep it somewhere safe.' : 'Could not save the backup.')));
                },
              ),
              OptionRow(
                icon: Icons.restore_rounded,
                title: 'Restore from a file',
                value: 'Replaces everything in the app with the backup',
                onTap: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (c) => AlertDialog(
                      title: const Text('Restore a backup?'),
                      content: const Text('Everything currently in DayMate is replaced by the backup.'),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                        TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Choose file')),
                      ],
                    ),
                  );
                  if (ok != true) return;
                  final r = await Native.restore();
                  if (!context.mounted || r == 'cancelled') return;
                  await state.refresh();
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(switch (r) {
                        'restored' => 'Backup restored.',
                        'invalid' => 'That file is not a DayMate backup.',
                        _ => 'Could not restore the backup.',
                      }),
                    ),
                  );
                },
              ),
              const SizedBox(height: 24),
              Center(
                child: Text('DayMate 1.19', style: TextStyle(fontSize: 13, color: grey)),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _switch(IconData icon, String title, String? value, String key, bool fallback) =>
      _switchRaw(icon, title, value, state.setting(key, fallback), (v) => state.updateSettings({key: v}));

  Widget _switchRaw(IconData icon, String title, String? value, bool on, ValueChanged<bool> onChanged) => OptionRow(
    icon: icon,
    title: title,
    value: value,
    trailing: Switch(value: on, onChanged: onChanged),
    onTap: () => onChanged(!on),
  );
}

/// One feature in General settings: what it does, an on/off switch, and its own settings.
class _FeatureCard extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String about;
  final bool on;
  final ValueChanged<bool> onChanged;
  final VoidCallback onSettings;
  final String settingsLabel;
  const _FeatureCard({
    required this.settingsLabel,
    required this.icon,
    required this.color,
    required this.title,
    required this.about,
    required this.on,
    required this.onChanged,
    required this.onSettings,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final grey = theme.colorScheme.onSurfaceVariant;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 6, 16, 4),
      decoration: BoxDecoration(
        color: on ? AppColors.accent.withValues(alpha: 0.05) : null,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: on ? AppColors.accent.withValues(alpha: 0.7) : theme.colorScheme.outlineVariant, width: 1.3),
      ),
      child: Column(
        children: [
          InkWell(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
            onTap: () => onChanged(!on),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 8, 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(color: color.withValues(alpha: 0.13), shape: BoxShape.circle),
                    child: Icon(icon, color: color, size: 21),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 2),
                        Text(about, style: TextStyle(fontSize: 12.5, color: grey, height: 1.35)),
                      ],
                    ),
                  ),
                  Semantics(
                    label: '$title on',
                    child: Switch(value: on, onChanged: onChanged),
                  ),
                ],
              ),
            ),
          ),
          if (on) ...[
            Divider(height: 1, color: theme.colorScheme.outlineVariant),
            InkWell(
              borderRadius: const BorderRadius.vertical(bottom: Radius.circular(16)),
              onTap: onSettings,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(66, 10, 14, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        settingsLabel,
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: theme.colorScheme.primary),
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded, color: grey),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ================================================================== Reminder settings

/// Settings that only affect reminders: how they sound and ring.
class ReminderSettingsScreen extends StatefulWidget {
  const ReminderSettingsScreen({super.key});

  @override
  State<ReminderSettingsScreen> createState() => _ReminderSettingsScreenState();
}

class _ReminderSettingsScreenState extends State<ReminderSettingsScreen> {
  final state = AppState.instance;

  int _int(String k, int d) => (state.settings[k] as num?)?.toInt() ?? d;

  String? get _phoneTip {
    final m = state.manufacturer;
    if (m.contains('xiaomi') || m.contains('redmi') || m.contains('poco')) {
      return 'Xiaomi / Redmi / POCO phones: in App info, turn on "Autostart" and set Battery saver to "No restrictions".';
    }
    if (m.contains('oppo') || m.contains('realme') || m.contains('oneplus')) {
      return 'OPPO / realme / OnePlus phones: in App info, allow "Auto launch" and "Allow background activity".';
    }
    if (m.contains('vivo') || m.contains('iqoo')) {
      return 'vivo / iQOO phones: in App info, allow "Autostart" and "High background power consumption".';
    }
    if (m.contains('huawei') || m.contains('honor')) {
      return 'Huawei / Honor phones: in App launch, turn off "Manage automatically" and allow all options.';
    }
    if (m.contains('samsung')) return 'Samsung phones: make sure DayMate is not in "Sleeping apps" in Battery settings.';
    return null;
  }

  Future<void> _pick(String title, String key, List<(int, String)> options, int current) async {
    final v = await chooseOne<int>(context, title: title, options: options, current: current);
    if (v != null) await state.updateSettings({key: v});
  }

  Future<void> _test() async {
    await Native.testAlarm(seconds: 5);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        duration: Duration(seconds: 5),
        content: Text('A test alert will ring in 5 seconds. You can lock your phone now.', style: TextStyle(fontSize: 14.5)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final grey = theme.colorScheme.onSurfaceVariant;
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final ringMin = _int('ringMinutes', 2);
        final autoRepeat = _int('autoRepeat', 3);
        final criticalMissing = _perms.any((x) => x.critical && state.permissions[x.key] == false);
        return Scaffold(
          appBar: AppBar(title: const Text('Reminder settings')),
          body: ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              if (criticalMissing)
                OptionRow(
                  icon: Icons.priority_high_rounded,
                  color: AppColors.red,
                  title: 'Reminders may not ring',
                  value: 'A permission is off. Tap to fix it in General settings.',
                  onTap: () => _push(context, const SettingsScreen()),
                ),
              OptionRow(
                icon: Icons.play_circle_outline_rounded,
                color: theme.brightness == Brightness.light ? AppColors.green : AppColors.accent,
                title: 'Try a test alert',
                value: 'Rings in 5 seconds',
                onTap: _test,
              ),
              if (_phoneTip != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.lightbulb_outline_rounded, size: 22, color: grey),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(_phoneTip!, style: TextStyle(fontSize: 13, color: grey)),
                      ),
                    ],
                  ),
                ),
              const GroupGap(title: 'Sound'),
              OptionRow(
                icon: Icons.music_note_rounded,
                title: 'Default sound',
                value: state.setting('defaultSoundName', 'Gentle Chime'),
                onTap: () async {
                  final picked = await Navigator.of(context).push<SoundOption>(
                    MaterialPageRoute(
                      builder: (_) => SoundPickerScreen(selectedUri: state.setting<String?>('defaultSoundUri', null), title: 'Default sound'),
                    ),
                  );
                  if (picked != null) await state.updateSettings({'defaultSoundUri': picked.uri, 'defaultSoundName': picked.title});
                },
              ),
              OptionRow(
                icon: Icons.timer_outlined,
                title: 'Ring for',
                value: ringMin == 1 ? '1 minute' : '$ringMin minutes',
                onTap: () => _pick('Ring for', 'ringMinutes', const [
                  (1, '1 minute'),
                  (2, '2 minutes'),
                  (3, '3 minutes'),
                  (5, '5 minutes'),
                  (10, '10 minutes'),
                ], ringMin),
              ),
              OptionRow(
                icon: Icons.replay_rounded,
                title: 'If I don\'t answer',
                value: autoRepeat == 0 ? 'Don\'t ring again' : 'Ring again $autoRepeat time${autoRepeat == 1 ? '' : 's'}',
                onTap: () => _pick('If I don\'t answer', 'autoRepeat', const [
                  (0, 'Don\'t ring again'),
                  (1, 'Ring again 1 time'),
                  (2, 'Ring again 2 times'),
                  (3, 'Ring again 3 times'),
                  (5, 'Ring again 5 times'),
                ], autoRepeat),
              ),
              _switch(Icons.volume_up_rounded, 'Always ring loud', 'Turns up the volume if it is too low', 'ensureVolume', true),
              _switch(Icons.trending_up_rounded, 'Start softly', 'Sound gets louder slowly', 'gradualVolume', true),
              _switch(Icons.vibration_rounded, 'Vibrate', null, 'vibrate', true),
              const GroupGap(),
              const GeneralSettingsLink(),
            ],
          ),
        );
      },
    );
  }

  Widget _switch(IconData icon, String title, String? value, String key, bool fallback) {
    final on = state.setting(key, fallback);
    return OptionRow(
      icon: icon,
      title: title,
      value: value,
      trailing: Switch(value: on, onChanged: (v) => state.updateSettings({key: v})),
      onTap: () => state.updateSettings({key: !on}),
    );
  }
}
