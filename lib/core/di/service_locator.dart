import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:neon_flap1_game/services/achievement_service.dart';
import 'package:neon_flap1_game/services/audio_service.dart';
import 'package:neon_flap1_game/firebase/firebase_service.dart';
import 'package:neon_flap1_game/firebase/firebase_refs.dart';
import 'package:neon_flap1_game/firebase/public_profile_service.dart';
import 'package:neon_flap1_game/services/ad/ad_analytics.dart';
import 'package:neon_flap1_game/services/ad/ad_service.dart';
import 'package:neon_flap1_game/services/ad/app_open_ad_service.dart';
import 'package:neon_flap1_game/services/ad/banner_ad_service.dart';
import 'package:neon_flap1_game/services/ad/interstitial_ad_service.dart';
import 'package:neon_flap1_game/services/ad/rewarded_ad_service.dart';
import 'package:neon_flap1_game/services/billing_service.dart';
import 'package:neon_flap1_game/firebase/ad_reward_service.dart';
import 'package:neon_flap1_game/services/coin_service.dart';
import 'package:neon_flap1_game/services/leaderboard_service.dart';
import 'package:neon_flap1_game/services/owned_characters_service.dart';
import 'package:neon_flap1_game/services/settings_service.dart';
import 'package:neon_flap1_game/services/storage_service.dart';
import 'package:neon_flap1_game/services/vibration_service.dart';
import 'package:neon_flap1_game/firebase/username_generator_service.dart';

/// Global service locator (GetIt). All services are registered as singletons
/// and initialised once at startup for a single source of truth.
final GetIt sl = GetIt.instance;

/// Bootstraps all services and loads persisted state before the UI starts.
Future<void> setupServiceLocator() async {
  final prefs = await SharedPreferences.getInstance();
  final storage = StorageService(prefs);
  sl.registerSingleton<StorageService>(storage);

  final settings = SettingsService(storage);
  await settings.load();
  sl.registerSingleton<SettingsService>(settings);

  final coins = CoinService(storage);
  await coins.load();
  sl.registerSingleton<CoinService>(coins);

  final owned = OwnedCharactersService(storage, coins);
  await owned.load();
  sl.registerSingleton<OwnedCharactersService>(owned);

  final audio = AudioService();
  await audio.init();
  sl.registerSingleton<AudioService>(audio);

  final achievements = AchievementService(storage);
  await achievements.load();
  sl.registerSingleton<AchievementService>(achievements);

  final leaderboard = LeaderboardService(storage);
  await leaderboard.load();
  sl.registerSingleton<LeaderboardService>(leaderboard);

  // Apply persisted volumes to the audio engine.
  await audio.setMusicVolume(settings.settings.musicVolume);
  await audio.setSfxVolume(settings.settings.sfxVolume);
  // React to future volume/vibration changes.
  settings.addListener(() {
    audio.setMusicVolume(settings.settings.musicVolume);
    audio.setSfxVolume(settings.settings.sfxVolume);
  });

  sl.registerSingleton<VibrationService>(VibrationService(settings));
  final adAnalytics = AdAnalytics();
  final bannerAdService = BannerAdService(adAnalytics);
  final interstitialAdService = InterstitialAdService(storage, adAnalytics);
  final appOpenAdService = AppOpenAdService(adAnalytics);
  final rewardedAdService = RewardedAdService(storage, adAnalytics);
  final adRewardSync = AdRewardService(FirebaseRefs(FirebaseFirestore.instance));
  final adService = AdService(
    adAnalytics,
    bannerAdService,
    interstitialAdService,
    appOpenAdService,
    rewardedAdService,
    adRewardSync,
  );
  await adService.init();
  sl.registerSingleton<AdService>(adService);
  final billingService = BillingService(coins);
  await billingService.init();
  sl.registerSingleton<BillingService>(billingService);

  // Firebase: sign in anonymously, load/create the cloud profile and adopt the
  // best cloud values (coins / high score) so progress is restored.
  final firebaseService = FirebaseService(
    FirebaseAuth.instance,
    FirebaseFirestore.instance,
  );
  final bootstrap = await firebaseService.bootstrap(
    localCoins: coins.coins,
    localHighScore: coins.bestScore,
    avatarId: owned.selectedId,
  );
  if (bootstrap != null) {
    if (bootstrap.coins != coins.coins) {
      await coins.setFromCloud(bootstrap.coins);
    }
    if (bootstrap.highScore != coins.bestScore) {
      await coins.setBestScoreFromCloud(bootstrap.highScore);
    }
  }
  sl.registerSingleton<FirebaseService>(firebaseService);

  final usernameGenerator = UsernameGeneratorService(
    firestore: FirebaseFirestore.instance,
  );
  sl.registerSingleton<UsernameGeneratorService>(usernameGenerator);

  final publicProfile = PublicProfileService(FirebaseFirestore.instance);
  sl.registerSingleton<PublicProfileService>(publicProfile);

  // Auto-sync local changes to the cloud once Firebase is ready.
  coins.addListener(() {
    firebaseService.syncCoins(coins.coins);
    firebaseService.player.syncCloudSave(
      coins: coins.coins,
      highScore: coins.bestScore,
    );
  });
  owned.addListener(() {
    firebaseService.syncInventory(
      selectedBird: owned.selectedId,
      ownedBirds: owned.unlocked.toList(),
    );
  });
  settings.addListener(() {
    final s = settings.settings;
    firebaseService.syncSettings(
      music: s.musicVolume > 0,
      sound: s.sfxVolume > 0,
      vibration: s.vibration,
    );
  });
}
