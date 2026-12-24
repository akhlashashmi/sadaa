import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_theme.dart';

/// Monochrome interactive key-chord recorder for Windows & Linux global hotkeys.
class DesktopHotkeyDialog extends StatefulWidget {
  final String currentHotkey;

  const DesktopHotkeyDialog({
    super.key,
    required this.currentHotkey,
  });

  static Future<String?> show(
    BuildContext context, {
    required String currentHotkey,
  }) {
    return showDialog<String>(
      context: context,
      builder: (_) => DesktopHotkeyDialog(currentHotkey: currentHotkey),
    );
  }

  @override
  State<DesktopHotkeyDialog> createState() => _DesktopHotkeyDialogState();
}

class _DesktopHotkeyDialogState extends State<DesktopHotkeyDialog> {
  final FocusNode _focusNode = FocusNode();
  late String _captured;
  String? _hint;

  @override
  void initState() {
    super.initState();
    _captured = widget.currentHotkey;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  bool _isModifierOnly(LogicalKeyboardKey key) {
    return key == LogicalKeyboardKey.controlLeft ||
        key == LogicalKeyboardKey.controlRight ||
        key == LogicalKeyboardKey.shiftLeft ||
        key == LogicalKeyboardKey.shiftRight ||
        key == LogicalKeyboardKey.altLeft ||
        key == LogicalKeyboardKey.altRight ||
        key == LogicalKeyboardKey.metaLeft ||
        key == LogicalKeyboardKey.metaRight;
  }

  String _formatKeyLabel(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.space) return 'Space';
    if (key == LogicalKeyboardKey.enter) return 'Enter';
    if (key == LogicalKeyboardKey.tab) return 'Tab';
    if (key == LogicalKeyboardKey.backslash) return 'Backslash';
    if (key == LogicalKeyboardKey.slash) return 'Slash';
    if (key == LogicalKeyboardKey.period) return 'Period';
    if (key == LogicalKeyboardKey.comma) return 'Comma';
    if (key == LogicalKeyboardKey.semicolon) return 'Semicolon';
    if (key.keyLabel.isNotEmpty && key.keyLabel.trim().isNotEmpty) {
      return key.keyLabel.length == 1
          ? key.keyLabel.toUpperCase()
          : key.keyLabel;
    }
    return '';
  }

  void _handleKey(KeyEvent event) {
    if (event is! KeyDownEvent) return;
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      Navigator.of(context).pop();
      return;
    }
    if (_isModifierOnly(event.logicalKey)) return;

    final pressed = HardwareKeyboard.instance.logicalKeysPressed;
    final hasCtrl = pressed.contains(LogicalKeyboardKey.controlLeft) ||
        pressed.contains(LogicalKeyboardKey.controlRight);
    final hasShift = pressed.contains(LogicalKeyboardKey.shiftLeft) ||
        pressed.contains(LogicalKeyboardKey.shiftRight);
    final hasAlt = pressed.contains(LogicalKeyboardKey.altLeft) ||
        pressed.contains(LogicalKeyboardKey.altRight);
    final hasMeta = pressed.contains(LogicalKeyboardKey.metaLeft) ||
        pressed.contains(LogicalKeyboardKey.metaRight);

    final isFunctionKey =
        event.logicalKey.keyId >= LogicalKeyboardKey.f1.keyId &&
            event.logicalKey.keyId <= LogicalKeyboardKey.f12.keyId;

    if (!hasCtrl && !hasAlt && !hasMeta && !isFunctionKey) {
      setState(() {
        _hint = 'Include Ctrl, Alt, or use a function key (F1–F12).';
      });
      return;
    }

    final label = _formatKeyLabel(event.logicalKey);
    if (label.isEmpty) return;

    final parts = <String>[
      if (hasCtrl) 'Ctrl',
      if (hasShift) 'Shift',
      if (hasAlt) 'Alt',
      if (hasMeta) 'Super',
      label,
    ];

    setState(() {
      _captured = parts.join('+');
      _hint = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    return KeyboardListener(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: _handleKey,
      child: AlertDialog(
        title: const Text('Set global shortcut'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Press the key combination you want to use from any app to start and stop recording.',
              style: TextStyle(
                color: palette.textSecondary,
                fontSize: 13,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 16),
            Container(
              height: 56,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: palette.surfaceHigh,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: palette.borderStrong),
              ),
              child: Text(
                _captured,
                style: TextStyle(
                  color: palette.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.4,
                ),
              ),
            ),
            if (_hint != null) ...[
              const SizedBox(height: 8),
              Text(
                _hint!,
                style: TextStyle(
                  color: palette.textSecondary,
                  fontSize: 11.5,
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => setState(() {
              _captured = 'Ctrl+Shift+Space';
              _hint = null;
            }),
            child: const Text('Reset'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(_captured),
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}
