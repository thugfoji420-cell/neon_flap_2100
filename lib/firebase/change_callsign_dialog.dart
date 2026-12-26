import 'package:flutter/material.dart';

import 'package:neon_flap1_game/core/di/service_locator.dart';
import 'package:neon_flap1_game/core/theme/app_theme.dart';
import 'package:neon_flap1_game/firebase/firebase_service.dart';
import 'package:neon_flap1_game/firebase/username_service.dart';
import 'package:neon_flap1_game/widgets/neon_button.dart';

/// "Change Callsign" dialog used from Settings. Verifies uniqueness, rewrites
/// the profile + uniqueness index via a batched write (with rollback handled by
/// [UsernameService]), and reports inline errors.
Future<void> showChangeCallsignDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const _ChangeCallsignDialog(),
  );
}

class _ChangeCallsignDialog extends StatefulWidget {
  const _ChangeCallsignDialog();

  @override
  State<_ChangeCallsignDialog> createState() => _ChangeCallsignDialogState();
}

class _ChangeCallsignDialogState extends State<_ChangeCallsignDialog> {
  final _controller = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });

    final firebase = sl<FirebaseService>();
    final uid = firebase.uid;
    if (uid == null) {
      setState(() {
        _saving = false;
        _error = 'Network error. Please retry.';
      });
      return;
    }

    final result = await firebase.usernameService.change(uid, _controller.text);
    if (!mounted) return;

    switch (result) {
      case UsernameResult.success:
        if (mounted) Navigator.of(context).pop();
        return;
      case UsernameResult.taken:
        setState(() {
          _saving = false;
          _error = 'This Callsign is already in use.';
        });
        break;
      case UsernameResult.invalid:
        setState(() {
          _saving = false;
          _error = 'Invalid callsign.';
        });
        break;
      case UsernameResult.error:
        setState(() {
          _saving = false;
          _error = 'Network error. Please retry.';
        });
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final firebase = sl<FirebaseService>();
    return Dialog(
      backgroundColor: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          color: NeonPalette.backgroundDark,
          border: Border.all(color: NeonPalette.cyan.withOpacity(0.5)),
          boxShadow: [
            BoxShadow(
              color: NeonPalette.cyan.withOpacity(0.25),
              blurRadius: 28,
              spreadRadius: 2,
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('CHANGE CALLSIGN', style: NeonTextStyle.heading),
            const SizedBox(height: 8),
            Text(
              'Current: ${firebase.username}',
              style: NeonTextStyle.label,
            ),
            const SizedBox(height: 16),
            Form(
              key: _formKey,
              child: TextFormField(
                controller: _controller,
                autofocus: true,
                enabled: !_saving,
                maxLength: 16,
                textCapitalization: TextCapitalization.none,
                style: NeonTextStyle.heading.copyWith(fontSize: 18),
                decoration: InputDecoration(
                  hintText: 'new_callsign',
                  hintStyle: NeonTextStyle.label,
                  filled: true,
                  fillColor: NeonPalette.backgroundDeep,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(
                        color: NeonPalette.cyan.withOpacity(0.5)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: NeonPalette.cyan),
                  ),
                  errorBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: NeonPalette.red),
                  ),
                  counterStyle: NeonTextStyle.label,
                ),
                validator: (v) => firebase.usernameService.validateFormat(v ?? ''),
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
                onFieldSubmitted: (_) => _save(),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: NeonTextStyle.body.copyWith(color: NeonPalette.red),
              ),
            ],
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: NeonButton(
                    label: 'CANCEL',
                    color: NeonPalette.red,
                    onPressed: _saving ? null : () => Navigator.pop(context),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: NeonButton(
                    label: _saving ? 'SAVING...' : 'SAVE',
                    color: NeonPalette.green,
                    onPressed: _saving ? null : _save,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
