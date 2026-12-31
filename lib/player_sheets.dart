import 'package:flutter/material.dart';

const _accent = Color(0xFFFF8A2B);
const _sheetColor = Color(0xFF16161F);

class PlayerSettings {
  String enhancePreset = 'Off';
  double sharpness = 0.0;
  bool deband = false;
  double longPressRate = 2.0;
  int controlsHideSeconds = 4;
  double audioBoost = 1.0;
  double audioDelay = 0.0;
  double subtitleScale = 1.0;
  double subtitlePosition = 100.0;
  double subtitleDelay = 0.0;

  void reset() {
    enhancePreset = 'Off';
    sharpness = 0.0;
    deband = false;
    longPressRate = 2.0;
    controlsHideSeconds = 4;
    audioBoost = 1.0;
    audioDelay = 0.0;
    subtitleScale = 1.0;
    subtitlePosition = 100.0;
    subtitleDelay = 0.0;
  }
}

class PlayerSheetOption {
  const PlayerSheetOption({
    required this.title,
    this.subtitle,
    this.selected = false,
    this.onSelected,
  });

  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback? onSelected;
}

Future<void> showPlayerOptionsSheet(
  BuildContext context,
  String title,
  List<PlayerSheetOption> options,
) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: _sheetColor,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: options
                    .map(
                      (option) => ListTile(
                        title: Text(option.title),
                        subtitle: option.subtitle == null
                            ? null
                            : Text(option.subtitle!),
                        trailing: option.selected
                            ? const Icon(Icons.check, color: _accent)
                            : null,
                        onTap: () {
                          Navigator.pop(ctx);
                          option.onSelected?.call();
                        },
                      ),
                    )
                    .toList(),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Future<void> showPlayerSettingsSheet(
  BuildContext context, {
  required PlayerSettings settings,
  required VoidCallback onChanged,
  required VoidCallback onReset,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: _sheetColor,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.88),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Player Settings',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      onReset();
                      Navigator.pop(ctx);
                    },
                    child: const Text('Reset All'),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: StatefulBuilder(
                builder: (context, refresh) => ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                  shrinkWrap: true,
                  children: [
                    _section('Video'),
                    _choice(
                      'Anime Enhance / Upscale',
                      settings.enhancePreset,
                      const ['Off', 'Crisp HD', 'Vivid'],
                      (value) {
                        settings.enhancePreset = value;
                        _notify(refresh, onChanged);
                      },
                    ),
                    _slider(
                      'Sharpness',
                      settings.sharpness,
                      0,
                      1,
                      (value) {
                        settings.sharpness = value;
                        _notify(refresh, onChanged);
                      },
                      valueLabel: settings.sharpness.toStringAsFixed(2),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Deband'),
                      value: settings.deband,
                      activeColor: _accent,
                      onChanged: (value) {
                        settings.deband = value;
                        _notify(refresh, onChanged);
                      },
                    ),
                    _section('Controls'),
                    _choice(
                      'Long-press speed boost',
                      '${settings.longPressRate.toStringAsFixed(1)}x',
                      const ['1.5x', '2.0x', '2.5x'],
                      (value) {
                        settings.longPressRate =
                            double.parse(value.replaceFirst('x', ''));
                        _notify(refresh, onChanged);
                      },
                    ),
                    _choice(
                      'Controls auto-hide',
                      '${settings.controlsHideSeconds}s',
                      const ['2s', '4s', '6s'],
                      (value) {
                        settings.controlsHideSeconds =
                            int.parse(value.replaceFirst('s', ''));
                        _notify(refresh, onChanged);
                      },
                    ),
                    _section('Audio'),
                    _slider(
                      'Audio Boost',
                      settings.audioBoost * 100,
                      100,
                      200,
                      (value) {
                        settings.audioBoost = value / 100;
                        _notify(refresh, onChanged);
                      },
                      valueLabel: '${(settings.audioBoost * 100).round()}%',
                      divisions: 100,
                    ),
                    _slider(
                      'Audio Delay',
                      settings.audioDelay,
                      -5,
                      5,
                      (value) {
                        settings.audioDelay = value;
                        _notify(refresh, onChanged);
                      },
                      valueLabel: _seconds(settings.audioDelay),
                      divisions: 20,
                    ),
                    _section('Subtitles'),
                    _slider(
                      'Subtitle Size',
                      settings.subtitleScale,
                      0.6,
                      1.6,
                      (value) {
                        settings.subtitleScale = value;
                        _notify(refresh, onChanged);
                      },
                      valueLabel: '${settings.subtitleScale.toStringAsFixed(1)}x',
                      divisions: 20,
                    ),
                    _slider(
                      'Subtitle Height / Position',
                      settings.subtitlePosition,
                      55,
                      100,
                      (value) {
                        settings.subtitlePosition = value;
                        _notify(refresh, onChanged);
                      },
                      valueLabel: '${settings.subtitlePosition.round()}%',
                      divisions: 45,
                    ),
                    _slider(
                      'Subtitle Delay',
                      settings.subtitleDelay,
                      -5,
                      5,
                      (value) {
                        settings.subtitleDelay = value;
                        _notify(refresh, onChanged);
                      },
                      valueLabel: _seconds(settings.subtitleDelay),
                      divisions: 20,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Widget _section(String title) => Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 4),
      child: Text(
        title,
        style: const TextStyle(
          color: _accent,
          fontWeight: FontWeight.w600,
        ),
      ),
    );

Widget _choice(
  String title,
  String value,
  List<String> options,
  ValueChanged<String> onChanged,
) =>
    ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      trailing: DropdownButton<String>(
        value: value,
        dropdownColor: _sheetColor,
        underline: const SizedBox.shrink(),
        items: options
            .map((option) =>
                DropdownMenuItem(value: option, child: Text(option)))
            .toList(),
        onChanged: (option) {
          if (option != null) onChanged(option);
        },
      ),
    );

Widget _slider(
  String title,
  double value,
  double min,
  double max,
  ValueChanged<double> onChanged, {
  required String valueLabel,
  int? divisions,
}) =>
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(title)),
            Text(valueLabel, style: const TextStyle(color: Colors.white70)),
          ],
        ),
        Slider(
          value: value.clamp(min, max).toDouble(),
          min: min,
          max: max,
          divisions: divisions,
          activeColor: _accent,
          onChanged: onChanged,
        ),
      ],
    );

void _notify(StateSetter refresh, VoidCallback onChanged) {
  onChanged();
  refresh(() {});
}

String _seconds(double value) => '${value >= 0 ? '+' : ''}${value.toStringAsFixed(1)}s';
