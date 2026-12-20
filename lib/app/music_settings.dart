import 'package:material_ui/material_ui.dart';

import '../design_system/liquid_glass.dart';
import '../design_system/music_components.dart';
import '../design_system/music_theme.dart';
import '../features/library/local_library.dart';
import 'music_preview.dart';

class SettingRow extends StatelessWidget {
  const SettingRow({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
    this.value,
    this.control,
    this.badge,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String description;
  final String? value;
  final String? badge;
  final Widget? control;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
      minVerticalPadding: 7,
      leading: CircleAvatar(
        radius: 20,
        backgroundColor: colors.surfaceContainerHigh,
        foregroundColor: colors.onSurface,
        child: Icon(icon, size: 19),
      ),
      title: Row(
        children: [
          Flexible(child: Text(title, style: MusicTheme.title)),
          if (badge case final label?) ...[
            const SizedBox(width: 6),
            Flexible(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.primary.withValues(alpha: .16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  child: Text(
                    label,
                    style: TextStyle(
                      color: colors.primary,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
      subtitle: Text(
        description,
        style: MusicTheme.caption(context),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing:
          control ??
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (value case final text?)
                Text(text, style: MusicTheme.caption(context)),
              const Icon(Icons.chevron_right_rounded, size: 19),
            ],
          ),
      onTap: onTap,
    );
  }
}

class Toggle extends StatelessWidget {
  const Toggle({
    super.key,
    required this.value,
    required this.label,
    this.onChanged,
  });

  final bool value;
  final String label;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    child: Switch(
      value: value,
      onChanged: onChanged,
      thumbColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.selected) ? Colors.black : Colors.white,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? Colors.white
            : const Color(0xff424449),
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
  );
}

class SettingsLabel extends StatelessWidget {
  const SettingsLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 23, bottom: 6),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: MusicTheme.caption(context).copyWith(
          fontSize: 11,
          letterSpacing: 1.6,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}

class ProfileCard extends StatelessWidget {
  const ProfileCard({
    super.key,
    this.email,
    this.preview = false,
    this.onSignOut,
    this.onOpen,
  });

  final String? email;
  final bool preview;
  final VoidCallback? onSignOut;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final handle = email?.split('@').first;
    return Card(
      margin: const EdgeInsets.only(top: 4),
      elevation: 0,
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(
          color: Theme.of(context).brightness == Brightness.dark
              ? const Color(0x14ffffff)
              : const Color(0x14000000),
          width: .8,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        minVerticalPadding: 12,
        contentPadding: const EdgeInsets.symmetric(horizontal: 13),
        leading: preview
            ? CircleAvatar(
                radius: 22,
                backgroundImage: previewPortraits['Mira Vale'] == null
                    ? null
                    : AssetImage(previewPortraits['Mira Vale']!),
              )
            : const CircleAvatar(
                radius: 22,
                backgroundColor: Color(0xff262d29),
                child: RevolvixMark(size: 26),
              ),
        title: Text(
          handle ?? (preview ? 'Mira Vale' : 'Local profile'),
          style: MusicTheme.title,
        ),
        subtitle: Text(
          handle != null
              ? '@$handle'
              : preview
              ? '@miravale'
              : 'On this device',
          style: MusicTheme.caption(context),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: onSignOut == null
            ? null
            : IconButton.filledTonal(
                tooltip: 'Sign out',
                onPressed: onSignOut,
                style: IconButton.styleFrom(
                  backgroundColor: const Color(0xff482529),
                  foregroundColor: const Color(0xffffa1a7),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                icon: const Icon(Icons.logout_rounded),
              ),
        onTap: onOpen,
      ),
    );
  }
}

class PreviewAudioSettings extends StatefulWidget {
  const PreviewAudioSettings({
    super.key,
    required this.library,
    this.liveBackground,
    this.dock,
  });

  final Widget? liveBackground;
  final Widget? dock;

  final LocalLibrary library;

  @override
  State<PreviewAudioSettings> createState() => _PreviewAudioSettingsState();
}

class _PreviewAudioSettingsState extends State<PreviewAudioSettings> {
  Widget _toggle(
    String key,
    IconData icon,
    String title,
    String detail, {
    bool initial = false,
    String? badge,
  }) {
    final value =
        widget.library.setting('preview-$key') ?? (initial ? 'on' : 'off');
    void update(bool next) => setState(
      () => widget.library.saveSetting('preview-$key', next ? 'on' : 'off'),
    );
    return SettingRow(
      icon: icon,
      title: title,
      description: detail,
      badge: badge,
      onTap: () => update(value != 'on'),
      control: Toggle(value: value == 'on', label: title, onChanged: update),
    );
  }

  Widget _choice(
    String key,
    IconData icon,
    String title,
    String detail,
    List<String> options, {
    String? badge,
  }) {
    final value = widget.library.setting('preview-$key') ?? options.first;
    return SettingRow(
      icon: icon,
      title: title,
      description: detail,
      value: value,
      badge: badge,
      onTap: () async {
        final selected = await Navigator.push<String>(
          context,
          MaterialPageRoute(
            builder: (page) => MusicDetailPage(
              title: title,
              dock: widget.dock,
              body: ListView(
                padding: const EdgeInsets.symmetric(vertical: 12),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 20),
                    child: Text(detail, style: MusicTheme.caption(context)),
                  ),
                  for (final option in options)
                    ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      selected: option == value,
                      selectedTileColor: Theme.of(page)
                          .colorScheme
                          .surfaceContainerHigh,
                      title: Text(option),
                      trailing: option == value
                          ? const Icon(Icons.check_rounded)
                          : null,
                      onTap: () => Navigator.pop(page, option),
                    ),
                ],
              ),
            ),
          ),
        );
        if (selected != null && mounted) {
          setState(() => widget.library.saveSetting('preview-$key', selected));
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) => widget.liveBackground != null
      ? _lyricsSettings()
      : Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SettingsLabel('PLAYBACK'),
            Text(
              'Preview audio preferences',
              style: MusicTheme.caption(context),
            ),
            _toggle(
              'automix',
              Icons.auto_awesome_outlined,
              'AutoMix',
              'Blend the end of one track into the next.',
              badge: 'Beta',
            ),
            _choice(
              'automix-performance',
              Icons.speed_outlined,
              'AutoMix Performance',
              'Balance transition detail and system resources.',
              ['Balanced', 'Performance', 'Quality'],
            ),
            _toggle(
              'skip-silence',
              Icons.skip_next_outlined,
              'Skip Silence',
              'Shorten silent gaps during playback.',
            ),
            _toggle(
              'spatial',
              Icons.surround_sound_outlined,
              'Spatial Audio',
              'Add depth to the listening experience.',
            ),
            _choice(
              'precision',
              Icons.multitrack_audio_rounded,
              'Output Precision',
              'Select the output sample format.',
              ['32-bit float', '24-bit PCM', '16-bit PCM'],
            ),
            _choice(
              'pipeline',
              Icons.account_tree_outlined,
              'Audio Pipeline',
              'Choose how playback is routed.',
              ['Automatic', 'System'],
            ),
            _choice(
              'equalizer',
              Icons.equalizer_rounded,
              'Equalizer',
              'Choose a preset for the preview.',
              ['Flat', 'Bass boost', 'Voice'],
            ),
            const SettingsLabel('AUDIO QUALITY'),
            _choice(
              'sources',
              Icons.source_outlined,
              'Sources',
              'Choose a preferred audio source.',
              ['Automatic', 'Local library'],
            ),
            _choice(
              'wifi',
              Icons.wifi_rounded,
              'On Wi-Fi',
              'Preferred quality while on Wi-Fi.',
              ['Lossless', 'High', 'Standard'],
              badge: 'In use',
            ),
            _choice(
              'mobile',
              Icons.signal_cellular_alt_rounded,
              'On mobile data',
              'Preferred quality while on mobile data.',
              ['Lossless', 'High', 'Standard'],
            ),
            _toggle(
              'atmos',
              Icons.spatial_audio_off_outlined,
              'Dolby Atmos',
              'Prefer an Atmos mix when available.',
              initial: true,
            ),
            _toggle(
              'bit-exact',
              Icons.album_outlined,
              'Bit-Exact PCM',
              'Send PCM at its original resolution.',
            ),
          ],
        );
  Widget _lyricsSettings() => Column(
    children: [
      _choice(
        'lyrics-source',
        Icons.lyrics_outlined,
        'Lyrics sources',
        'Choose where to look for synced lyrics.',
        ['LRCLIB', 'Local'],
      ),
      _choice(
        'translation',
        Icons.translate_rounded,
        'Translation language',
        'Choose the language shown by the translation control.',
        ['Original', 'Hindi'],
      ),
      _choice(
        'lyrics-style',
        Icons.format_size_rounded,
        'Lyrics Style',
        'Choose how active lines are styled.',
        ['Apple Music', 'Classic'],
      ),
      _toggle(
        'linear-progress',
        Icons.linear_scale_rounded,
        'Linear Progress Bar',
        'Use a straight track timeline.',
        initial: true,
      ),
      widget.liveBackground!,
      _toggle(
        'immersive',
        Icons.fullscreen_rounded,
        'Immersive Player Mode',
        'Keep the artwork and controls in focus.',
        initial: true,
      ),
      _choice(
        'transition',
        Icons.animation_rounded,
        'Music Change Transition',
        'Choose how artwork enters the player.',
        ['Sketch', 'Fade', 'None'],
      ),
    ],
  );
}
