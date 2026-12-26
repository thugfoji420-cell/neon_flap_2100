import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'package:neon_flap1_game/core/di/service_locator.dart';
import 'package:neon_flap1_game/core/theme/app_theme.dart';
import 'package:neon_flap1_game/firebase/firebase_service.dart';
import 'package:neon_flap1_game/firebase/username_generator_service.dart';
import 'package:neon_flap1_game/firebase/username_service.dart';
import 'package:neon_flap1_game/widgets/animated_background.dart';

/// Availability states for the callsign input.
enum _AvailabilityStatus {
  idle,
  checking,
  available,
  taken,
  invalid,
  networkError,
}

/// Full-screen first-launch callsign picker. The game cannot continue until a
/// valid, globally-unique username is claimed. Network failures surface inline
/// so the player can retry without being stuck.
class ChooseCallsignScreen extends StatefulWidget {
  const ChooseCallsignScreen({super.key, required this.onComplete});

  final VoidCallback onComplete;

  @override
  State<ChooseCallsignScreen> createState() => _ChooseCallsignScreenState();
}

class _ChooseCallsignScreenState extends State<ChooseCallsignScreen>
    with SingleTickerProviderStateMixin {
  final _controller = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  late final AnimationController _anim;
  late final Animation<double> _fade;
  late final AnimationController _glowAnim;
  late final Animation<double> _glowPulse;

  bool _checking = false;
  String? _inlineError;

  _AvailabilityStatus _status = _AvailabilityStatus.idle;
  String? _availabilityMessage;
  Timer? _debounceTimer;
  Timer? _scanTimer;
  double _scanProgress = 0;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _fade = CurvedAnimation(parent: _anim, curve: Curves.easeOut);
    _anim.forward();

    _glowAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    )..repeat(reverse: true);
    _glowPulse = CurvedAnimation(parent: _glowAnim, curve: Curves.easeInOut);

    _controller.addListener(_onTextChanged);
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _scanTimer?.cancel();
    _controller.removeListener(_onTextChanged);
    _controller.dispose();
    _anim.dispose();
    _glowAnim.dispose();
    super.dispose();
  }

  void _onTextChanged() {
    final text = _controller.text;
    if (text.isEmpty) {
      _setStatus(_AvailabilityStatus.idle);
      return;
    }

    final validator = sl<FirebaseService>().usernameService.validator;
    final error = validator.validate(text);

    if (error != null) {
      _setStatus(_AvailabilityStatus.invalid);
      return;
    }

    _setStatus(_AvailabilityStatus.idle);
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 600), () {
      _checkAvailability(text);
    });
  }

  void _setStatus(_AvailabilityStatus status) {
    setState(() {
      _status = status;
      switch (status) {
        case _AvailabilityStatus.idle:
          _availabilityMessage = null;
          _scanProgress = 0;
          break;
        case _AvailabilityStatus.checking:
          _availabilityMessage = 'SCANNING DATABASE...';
          _inlineError = null;
          break;
        case _AvailabilityStatus.available:
          _availabilityMessage = 'CALLSIGN AVAILABLE';
          _scanProgress = 1;
          break;
        case _AvailabilityStatus.taken:
          _availabilityMessage = 'CALLSIGN TAKEN';
          _scanProgress = 0;
          break;
        case _AvailabilityStatus.invalid:
          _availabilityMessage = null;
          _scanProgress = 0;
          break;
        case _AvailabilityStatus.networkError:
          _availabilityMessage = 'NETWORK ERROR';
          _scanProgress = 0;
          break;
      }
    });
  }

  Future<void> _checkAvailability(String value) async {
    if (value.isEmpty) return;

    _setStatus(_AvailabilityStatus.checking);
    _startScanAnimation();

    final firebase = sl<FirebaseService>();
    final uid = firebase.uid;

    if (uid == null) {
      _stopScanAnimation();
      _setStatus(_AvailabilityStatus.networkError);
      return;
    }

    try {
      final repo = firebase.usernameService;
      final lower = repo.toLookupKey(value);
      final taken = firebase.usernameService
          .validator
          .validate(value) != null;

      if (!mounted) return;

      if (taken) {
        _stopScanAnimation();
        _setStatus(_AvailabilityStatus.invalid);
        return;
      }

      final isTaken = await _checkIfTaken(lower, uid);
      if (!mounted) return;

      _stopScanAnimation();
      _setStatus(isTaken
          ? _AvailabilityStatus.taken
          : _AvailabilityStatus.available);
    } catch (_) {
      _stopScanAnimation();
      _setStatus(_AvailabilityStatus.networkError);
    }
  }

  Future<bool> _checkIfTaken(String lower, String uid) async {
    try {
      final firestore = FirebaseFirestore.instance;
      final doc =
          await firestore.collection('usernames').doc(lower).get();
      if (!doc.exists) return false;
      final owner = doc.data()?['uid'] as String?;
      return owner != uid;
    } catch (_) {
      return false;
    }
  }

  void _startScanAnimation() {
    _scanTimer?.cancel();
    _scanProgress = 0;
    _scanTimer = Timer.periodic(const Duration(milliseconds: 50), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() {
        _scanProgress = (_scanProgress + 0.05).clamp(0.0, 0.95);
      });
    });
  }

  void _stopScanAnimation() {
    _scanTimer?.cancel();
    _scanTimer = null;
  }

  void _generateRandom() async {
    setState(() {
      _checking = true;
      _inlineError = null;
    });

    final generator = sl<UsernameGeneratorService>();
    final available = await generator.findAvailable();

    if (!mounted) return;

    setState(() {
      _checking = false;
    });

    if (available != null) {
      _controller.text = available;
      _onTextChanged();
    } else {
      setState(() {
        _inlineError = 'Could not find an available callsign. Try again.';
        _setStatus(_AvailabilityStatus.networkError);
      });
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_status != _AvailabilityStatus.available) {
      _checkAvailability(_controller.text);
      return;
    }

    setState(() {
      _checking = true;
      _inlineError = null;
    });

    final firebase = sl<FirebaseService>();
    final uid = firebase.uid;
    if (uid == null) {
      setState(() {
        _checking = false;
        _inlineError = 'Network error. Please retry.';
      });
      return;
    }

    final result = await firebase.usernameService.claim(uid, _controller.text);

    if (!mounted) return;
    switch (result) {
      case UsernameResult.success:
        widget.onComplete();
        return;
      case UsernameResult.taken:
        setState(() {
          _checking = false;
          _inlineError = 'This Callsign is already in use.';
          _setStatus(_AvailabilityStatus.taken);
        });
        break;
      case UsernameResult.invalid:
        setState(() {
          _checking = false;
          _inlineError = 'Invalid callsign.';
          _setStatus(_AvailabilityStatus.invalid);
        });
        break;
      case UsernameResult.error:
        setState(() {
          _checking = false;
          _inlineError = 'Network error. Please retry.';
          _setStatus(_AvailabilityStatus.networkError);
        });
        break;
    }
  }

  Color _getStatusColor() {
    switch (_status) {
      case _AvailabilityStatus.idle:
        return NeonPalette.cyan;
      case _AvailabilityStatus.checking:
        return NeonPalette.yellow;
      case _AvailabilityStatus.available:
        return NeonPalette.green;
      case _AvailabilityStatus.taken:
        return NeonPalette.red;
      case _AvailabilityStatus.invalid:
        return NeonPalette.red;
      case _AvailabilityStatus.networkError:
        return NeonPalette.red;
    }
  }

  Widget _buildAvailabilityIndicator() {
    final color = _getStatusColor();
    final text = _availabilityMessage;

    if (_status == _AvailabilityStatus.idle) return const SizedBox.shrink();

    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      margin: const EdgeInsets.only(top: 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withOpacity(0.6)),
        color: color.withOpacity(0.08),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_status == _AvailabilityStatus.checking)
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                value: _scanProgress,
                valueColor: AlwaysStoppedAnimation<Color>(color),
              ),
            )
          else ...[
            Icon(
              _status == _AvailabilityStatus.available
                  ? Icons.check_circle_rounded
                  : _status == _AvailabilityStatus.networkError
                      ? Icons.wifi_off_rounded
                      : Icons.error_rounded,
              size: 18,
              color: color,
            ),
            const SizedBox(width: 10),
          ],
          if (text != null)
            Text(
              text,
              style: TextStyle(
                fontFamily: NeonTextStyle.fontFamily,
                fontSize: 13,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.5,
                color: color,
                shadows: [Shadow(color: color, blurRadius: 8)],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCharCounter() {
    final length = _controller.text.length;
    final maxLength = 16;
    final color = length > maxLength
        ? NeonPalette.red
        : length >= maxLength - 2
            ? NeonPalette.yellow
            : NeonPalette.cyan;

    return AnimatedDefaultTextStyle(
      duration: const Duration(milliseconds: 200),
      style: TextStyle(
        fontFamily: NeonTextStyle.fontFamily,
        fontSize: 12,
        fontWeight: FontWeight.w600,
        letterSpacing: 1,
        color: color,
      ),
      child: Text('$length / $maxLength'),
    );
  }

  Widget _buildStatusIcon() {
    if (_status == _AvailabilityStatus.checking) {
      return SizedBox(
        width: 20,
        height: 20,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          value: _scanProgress,
          valueColor: const AlwaysStoppedAnimation<Color>(NeonPalette.yellow),
        ),
      );
    }

    if (_status == _AvailabilityStatus.available) {
      return Icon(
        Icons.check_circle_rounded,
        size: 22,
        color: NeonPalette.green,
      );
    }

    if (_status == _AvailabilityStatus.taken ||
        _status == _AvailabilityStatus.invalid ||
        _status == _AvailabilityStatus.networkError) {
      return Icon(
        Icons.cancel_rounded,
        size: 22,
        color: NeonPalette.red,
      );
    }

    return const SizedBox.shrink();
  }

  @override
  Widget build(BuildContext context) {
    final firebase = sl<FirebaseService>();
    final size = MediaQuery.of(context).size;
    final isSmallScreen = size.width < 360;

    return Scaffold(
      body: AnimatedBackground(
        accent: NeonPalette.cyan,
        child: SafeArea(
          child: FadeTransition(
            opacity: _fade,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final maxWidth = constraints.maxWidth > 500 ? 480.0 : double.infinity;
                final horizontalPadding = constraints.maxWidth > 500 ? 28.0 : 20.0;

                return Center(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.symmetric(
                      horizontal: horizontalPadding,
                      vertical: isSmallScreen ? 16 : 24,
                    ),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: maxWidth),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _buildHeader(),
                            SizedBox(height: isSmallScreen ? 20 : 32),
                            _buildInputSection(firebase, isSmallScreen),
                            SizedBox(height: isSmallScreen ? 16 : 20),
                            _buildRandomButton(isSmallScreen),
                            SizedBox(height: isSmallScreen ? 16 : 24),
                            _buildContinueButton(),
                            if (_inlineError != null) ...[
                              SizedBox(height: 16),
                              _buildInlineError(),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Column(
      children: [
        ShaderMask(
          shaderCallback: (bounds) => LinearGradient(
            colors: [
              NeonPalette.cyan,
              NeonPalette.magenta,
              NeonPalette.purple,
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ).createShader(bounds),
          child: const Text(
            'NEON FLAP',
            style: NeonTextStyle.title,
            textAlign: TextAlign.center,
          ),
        ),
        const SizedBox(height: 4),
        ShaderMask(
          shaderCallback: (bounds) => LinearGradient(
            colors: [
              NeonPalette.cyan,
              NeonPalette.white,
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ).createShader(bounds),
          child: Text(
            '2100',
            style: NeonTextStyle.heading.copyWith(
              color: NeonPalette.cyan,
              fontSize: 28,
            ),
            textAlign: TextAlign.center,
          ),
        ),
        const SizedBox(height: 32),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: NeonPalette.cyan.withOpacity(0.4)),
            color: NeonPalette.cyan.withOpacity(0.05),
          ),
          child: const Text(
            'CHOOSE YOUR CALLSIGN',
            style: TextStyle(
              fontFamily: NeonTextStyle.fontFamily,
              fontSize: 16,
              fontWeight: FontWeight.w800,
              letterSpacing: 3,
              color: NeonPalette.cyan,
              shadows: [Shadow(color: NeonPalette.cyan, blurRadius: 12)],
            ),
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );
  }

  Widget _buildInputSection(FirebaseService firebase, bool isSmallScreen) {
    final borderColor = _getStatusColor();
    final isAvailable = _status == _AvailabilityStatus.available;
    final isTaken = _status == _AvailabilityStatus.taken;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: borderColor.withOpacity(0.7),
          width: isAvailable || isTaken ? 2.5 : 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: borderColor.withOpacity(0.35),
            blurRadius: isAvailable ? 24 : 14,
            spreadRadius: isAvailable ? 2 : 1,
          ),
        ],
        gradient: LinearGradient(
          colors: [
            borderColor.withOpacity(0.06),
            NeonPalette.backgroundDeep,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'PILOT DESIGNATION',
                  style: TextStyle(
                    fontFamily: NeonTextStyle.fontFamily,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 2.5,
                    color: NeonPalette.cyan.withOpacity(0.8),
                  ),
                ),
              ),
              _buildCharCounter(),
            ],
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _controller,
            autofocus: true,
            enabled: !_checking,
            maxLength: 16,
            textCapitalization: TextCapitalization.none,
            textInputAction: TextInputAction.done,
            style: NeonTextStyle.heading.copyWith(
              fontSize: isSmallScreen ? 18 : 22,
              letterSpacing: 1.5,
              color: NeonPalette.white,
              shadows: [
                Shadow(
                  color: borderColor.withOpacity(0.6),
                  blurRadius: 16,
                ),
              ],
            ),
            decoration: InputDecoration(
              hintText: 'ENTER CALLSIGN...',
              hintStyle: TextStyle(
                fontFamily: NeonTextStyle.fontFamily,
                fontSize: isSmallScreen ? 16 : 18,
                fontWeight: FontWeight.w500,
                letterSpacing: 2,
                color: NeonPalette.white.withOpacity(0.25),
              ),
              filled: true,
              fillColor: NeonPalette.backgroundDeep.withOpacity(0.7),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                  color: NeonPalette.cyan.withOpacity(0.3),
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                  color: borderColor,
                  width: 2,
                ),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                  color: NeonPalette.cyan.withOpacity(0.3),
                ),
              ),
              errorBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(
                  color: NeonPalette.red,
                  width: 2,
                ),
              ),
              focusedErrorBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(
                  color: NeonPalette.red,
                  width: 2,
                ),
              ),
              contentPadding: EdgeInsets.symmetric(
                horizontal: 16,
                vertical: isSmallScreen ? 16 : 20,
              ),
              suffixIcon: Padding(
                padding: const EdgeInsets.only(right: 12),
                child: _buildStatusIcon(),
              ),
              counterStyle: const TextStyle(height: 0),
              counterText: '',
            ),
            validator: (v) {
              final error = firebase.usernameService.validateFormat(v ?? '');
              if (error != null) {
                _setStatus(_AvailabilityStatus.invalid);
                return null;
              }
              return null;
            },
            onChanged: (_) {
              if (_inlineError != null) {
                setState(() => _inlineError = null);
              }
            },
            onFieldSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 6),
          _buildAvailabilityIndicator(),
        ],
      ),
    );
  }

  Widget _buildRandomButton(bool isSmallScreen) {
    return SizedBox(
      width: double.infinity,
      child: TextButton.icon(
        onPressed: _checking ? null : _generateRandom,
        icon: AnimatedBuilder(
          animation: _glowPulse,
          builder: (context, child) {
            return Icon(
              Icons.casino_rounded,
              size: 18,
              color: _checking
                  ? NeonPalette.cyan.withOpacity(0.4)
                  : NeonPalette.cyan.withOpacity(0.7 + _glowPulse.value * 0.3),
            );
          },
        ),
        label: Text(
          'GENERATE RANDOM CALLSIGN',
          style: TextStyle(
            fontFamily: NeonTextStyle.fontFamily,
            fontSize: isSmallScreen ? 11 : 13,
            fontWeight: FontWeight.w700,
            letterSpacing: 2,
            color: _checking
                ? NeonPalette.cyan.withOpacity(0.4)
                : NeonPalette.cyan.withOpacity(0.9),
          ),
        ),
        style: TextButton.styleFrom(
          padding: EdgeInsets.symmetric(
            vertical: isSmallScreen ? 10 : 14,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(
              color: NeonPalette.cyan.withOpacity(0.3),
            ),
          ),
          backgroundColor: NeonPalette.cyan.withOpacity(0.04),
        ),
      ),
    );
  }

  Widget _buildContinueButton() {
    final isAvailable = _status == _AvailabilityStatus.available;
    final canSubmit = isAvailable && !_checking;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      width: double.infinity,
      height: 56,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: LinearGradient(
          colors: canSubmit
              ? [
                  NeonPalette.green.withOpacity(0.9),
                  NeonPalette.green.withOpacity(0.6),
                ]
              : [
                  NeonPalette.cyan.withOpacity(0.15),
                  NeonPalette.cyan.withOpacity(0.05),
                ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(
          color: canSubmit
              ? NeonPalette.green.withOpacity(0.9)
              : NeonPalette.cyan.withOpacity(0.4),
          width: 2,
        ),
        boxShadow: canSubmit
            ? [
                BoxShadow(
                  color: NeonPalette.green.withOpacity(0.5),
                  blurRadius: 20,
                  spreadRadius: 1,
                ),
              ]
            : [
                BoxShadow(
                  color: NeonPalette.cyan.withOpacity(0.2),
                  blurRadius: 12,
                ),
              ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: canSubmit ? _submit : null,
          borderRadius: BorderRadius.circular(14),
          child: Center(
            child: _checking
                ? Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          valueColor: const AlwaysStoppedAnimation<Color>(
                            Colors.black,
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      const Text(
                        'CONNECTING...',
                        style: TextStyle(
                          fontFamily: NeonTextStyle.fontFamily,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 3,
                          fontSize: 15,
                          color: Colors.black,
                        ),
                      ),
                    ],
                  )
                : Text(
                    isAvailable ? 'ENTER THE GRID' : 'CONNECT',
                    style: TextStyle(
                      fontFamily: NeonTextStyle.fontFamily,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 3,
                      fontSize: 15,
                      color: canSubmit
                          ? Colors.black
                          : NeonPalette.cyan.withOpacity(0.5),
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildInlineError() {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: NeonPalette.red.withOpacity(0.6)),
        color: NeonPalette.red.withOpacity(0.08),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.warning_rounded,
            size: 16,
            color: NeonPalette.red,
          ),
          const SizedBox(width: 10),
          Text(
            _inlineError!,
            style: TextStyle(
              fontFamily: NeonTextStyle.fontFamily,
              fontSize: 13,
              fontWeight: FontWeight.w600,
              letterSpacing: 1,
              color: NeonPalette.red,
            ),
          ),
        ],
      ),
    );
  }
}
