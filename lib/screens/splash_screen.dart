import 'package:flutter/material.dart';

import 'package:neon_flap1_game/core/di/service_locator.dart';
import 'package:neon_flap1_game/core/theme/app_theme.dart';
import 'package:neon_flap1_game/firebase/firebase_service.dart';
import 'package:neon_flap1_game/routing/route_transitions.dart';
import 'package:neon_flap1_game/screens/choose_callsign_screen.dart';
import 'package:neon_flap1_game/screens/main_menu_screen.dart';
import 'package:neon_flap1_game/services/ad_service.dart';
import 'package:neon_flap1_game/widgets/animated_background.dart';

/// First screen. Shows the logo, then plays the (at most one) App Open Ad and
/// transitions to the main menu. Never blocks if the ad is unavailable.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    _boot();
  }

  Future<void> _boot() async {
    await Future.delayed(const Duration(milliseconds: 500));
    if (!mounted) return;
    final adService = sl<AdService>();

    final started = DateTime.now();
    while (!adService.isAppOpenAdLoaded &&
        DateTime.now().difference(started).inSeconds < 5) {
      await Future.delayed(const Duration(milliseconds: 500));
    }

    adService.maybeShowAppOpenAd(
      onComplete: () async {
        if (!mounted) return;
        final firebase = sl<FirebaseService>();
        if (firebase.isSignedIn && !firebase.hasUsername) {
          if (mounted) {
            await Navigator.of(context).pushReplacement(
              fadeRoute(ChooseCallsignScreen(
                onComplete: () {
                  if (mounted) {
                    replaceWithFade(context, const MainMenuScreen());
                  }
                },
              )),
            );
          }
          return;
        }

        if (firebase.isSignedIn &&
            firebase.hasDefaultUsername &&
            !(await firebase.callsignPromptCompleted)) {
          if (mounted) {
            await Navigator.of(context).pushReplacement(
              fadeRoute(ChooseCallsignScreen(
                onComplete: () async {
                  await firebase.setCallsignPromptCompleted();
                  if (mounted) {
                    replaceWithFade(context, const MainMenuScreen());
                  }
                },
              )),
            );
          }
          return;
        }

        if (mounted) replaceWithFade(context, const MainMenuScreen());
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: AnimatedBackground(
        accent: NeonPalette.magenta,
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('NEON FLAP', style: NeonTextStyle.title),
              const SizedBox(height: 6),
              Text('2100', style: NeonTextStyle.heading.copyWith(
                color: NeonPalette.cyan,
                fontSize: 34,
              )),
              const SizedBox(height: 40),
              const SizedBox(
                width: 40,
                height: 40,
                child: CircularProgressIndicator(
                  color: NeonPalette.cyan,
                  strokeWidth: 3,
                ),
              ),
              const SizedBox(height: 18),
              Text('INITIALIZING SYSTEM', style: NeonTextStyle.label),
            ],
          ),
        ),
      ),
    );
  }
}
