import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'package:neon_flap1_game/core/di/service_locator.dart';
import 'package:neon_flap1_game/services/ad_service.dart';

class BannerAdSlot extends StatelessWidget {
  const BannerAdSlot({super.key});

  @override
  Widget build(BuildContext context) {
    final ads = sl<AdService>();
    return AnimatedBuilder(
      animation: ads,
      builder: (_, __) {
        final banner = ads.bannerAd;
        if (banner == null) return const SizedBox.shrink();
        return SizedBox(
          height: 50,
          child: AdWidget(ad: banner),
        );
      },
    );
  }
}
