import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import '../features/library/local_library.dart';

/// The Windows player does not expose live filters. Keep the editor local
/// and export values separately from the active transport settings.
class WindowsEqualizer extends StatefulWidget {
  const WindowsEqualizer({super.key, required this.library});
  final LocalLibrary library;

  @override
  State<WindowsEqualizer> createState() => _WindowsEqualizerState();
}

class _WindowsEqualizerState extends State<WindowsEqualizer> {
  static const presets = <String, List<int>>{
    'Flat': [0, 0, 0, 0, 0, 0],
    'Analog Bass': [6, 4, 0, -1, 1, 5],
    'Vocal': [-2, 1, 5, 4, 1, 0],
    'Electronic': [5, 2, -1, 3, 5, 3],
    'Warm': [3, 2, 1, -1, -2, 2],
    'Acoustic': [2, 1, 2, 3, 2, 1],
  };
  static const hz = [60, 230, 910, 3600, 14000];
  static const labels = ['60 Hz', '230 Hz', '910 Hz', '3.6 kHz', '14 kHz'];
  late final values = List<int>.from(
    jsonDecode(widget.library.setting('desktop-eq-profile') ?? '[0,0,0,0,0,0]')
        as List,
  );
  String? error;

  Future<void> _export() async {
    try {
      final path = await getSaveLocation(
        suggestedName: 'REVOLVIX-EQ.txt',
        acceptedTypeGroups: const [
          XTypeGroup(label: 'Equalizer APO', extensions: ['txt']),
        ],
      );
      if (path == null || !mounted) return;
      final peak =
          values.take(5).reduce((a, b) => a > b ? a : b).clamp(0, 12) +
          values.last;
      final lines = [
        'Preamp: ${-peak} dB',
        if (values.last > 0)
          'Filter: ON LS Fc 100 Hz Gain ${values.last} dB Q 0.71',
        for (var i = 0; i < 5; i++)
          'Filter: ON PK Fc ${hz[i]} Hz Gain ${values[i]} dB Q 0.9',
      ];
      await XFile.fromData(utf8.encode(lines.join('\r\n'))).saveTo(path.path);
      if (mounted) setState(() => error = 'Exported Equalizer APO preset.');
    } on Object {
      if (mounted) setState(() => error = 'Could not export preset.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('Audio Pipeline & Equalizer'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Edit a preset for Equalizer APO. Windows playback in REVOLVIX does not apply these filters directly.',
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 5,
                children: [
                  for (final entry in presets.entries)
                    ChoiceChip(
                      label: Text(entry.key),
                      selected: entry.value.indexed.every(
                        (e) => values[e.$1] == e.$2,
                      ),
                      showCheckmark: false,
                      onSelected: (_) =>
                          setState(() => values.setAll(0, entry.value)),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  for (var i = 0; i < 5; i++)
                    Expanded(
                      child: Column(
                        children: [
                          Text(
                            '${values[i]} dB',
                            style: TextStyle(color: colors.primary),
                          ),
                          SizedBox(
                            height: 154,
                            child: RotatedBox(
                              quarterTurns: 3,
                              child: Slider(
                                min: -12,
                                max: 12,
                                divisions: 24,
                                value: values[i].toDouble(),
                                onChanged: (v) =>
                                    setState(() => values[i] = v.round()),
                              ),
                            ),
                          ),
                          Text(labels[i], style: const TextStyle(fontSize: 12)),
                        ],
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              Text('Analog Bass Boost    +${values.last} dB'),
              Slider(
                value: values.last.toDouble(),
                max: 12,
                divisions: 12,
                onChanged: (v) => setState(() => values.last = v.round()),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Song Radio Autoplay'),
                value: widget.library.setting('autoplay-radio') != 'off',
                onChanged: (v) => setState(
                  () => widget.library.saveSetting(
                    'autoplay-radio',
                    v ? 'on' : 'off',
                  ),
                ),
              ),
              if (error != null) Text(error!),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
        TextButton(onPressed: _export, child: const Text('Export preset')),
        FilledButton(
          onPressed: () {
            widget.library.saveSetting(
              'desktop-eq-profile',
              jsonEncode(values),
            );
            Navigator.pop(context);
          },
          child: const Text('Save preset'),
        ),
      ],
    );
  }
}
