import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import 'package:neon_flap1_game/core/di/service_locator.dart';
import 'package:neon_flap1_game/firebase/auth_service.dart';
import 'package:neon_flap1_game/firebase/daily_reward_service.dart';
import 'package:neon_flap1_game/firebase/firebase_refs.dart';
import 'package:neon_flap1_game/firebase/leaderboard_service.dart';
import 'package:neon_flap1_game/firebase/player_service.dart';
import 'package:neon_flap1_game/firebase/username_service.dart';
import 'package:neon_flap1_game/models/difficulty_config.dart';
import 'package:neon_flap1_game/services/storage_service.dart';

/// Single entry point that composes all Firebase sub-services and coordinates
/// the sync between local game state and Firestore.
///
/// The game always works offline: if sign-in fails or a write errors, local
/// SharedPreferences remains authoritative and the cloud simply catches up
/// later. Nothing here should ever throw into the UI.
class FirebaseService extends ChangeNotifier {
  FirebaseService(FirebaseAuth auth, FirebaseFirestore firestore)
      : _auth = AuthService(auth),
        _refs = FirebaseRefs(firestore) {
    _player = PlayerService(_refs);
    _leaderboard = CloudLeaderboardService(_refs);
    _dailyReward = DailyRewardService(_refs);
    _username = UsernameService(_refs);
  }

  final AuthService _auth;
  final FirebaseRefs _refs;
  late final PlayerService _player;
  late final CloudLeaderboardService _leaderboard;
  late final DailyRewardService _dailyReward;
  late final UsernameService _username;

  bool _initializing = true;

  bool get initializing => _initializing;
  bool get isSignedIn => _auth.isSignedIn;
  String? get uid => _auth.uid;
  String? get error => _auth.error;

  AuthService get auth => _auth;
  PlayerService get player => _player;
  CloudLeaderboardService get leaderboard => _leaderboard;
  DailyRewardService get dailyReward => _dailyReward;
  UsernameService get usernameService => _username;

  /// The player's display name, falling back to a UID-derived default.
  String get username => _player.username ?? 'Player';
  bool get hasUsername => _player.hasUsername;
  String? get usernameLower => _player.profile['usernameLower'] as String?;
  bool get hasDefaultUsername => _player.hasDefaultUsername;

  Future<bool> get callsignPromptCompleted async {
    final storage = sl<StorageService>();
    return storage.getBool('callsign_prompt_completed') ?? false;
  }

  Future<void> setCallsignPromptCompleted() async {
    final storage = sl<StorageService>();
    await storage.setBool('callsign_prompt_completed', true);
  }

  /// Signs in anonymously and loads/creates the player profile, adopting cloud
  /// coins / high score when they are higher than the local values.
  ///
  /// Returns a record describing any cloud values that should be applied back
  /// to the local services so the caller can keep everything consistent.
  Future<({int coins, int highScore})?> bootstrap({
    required int localCoins,
    required int localHighScore,
    required String avatarId,
  }) async {
    _initializing = true;
    final user = await _auth.ensureSignedIn();
    if (user == null) {
      _initializing = false;
      notifyListeners();
      return null;
    }

    final profile = await _player.loadOrCreate(
      user.uid,
      localCoins: localCoins,
      localHighScore: localHighScore,
      avatarId: avatarId,
    );

    final cloudCoins = (profile['coins'] as num?)?.toInt() ?? 0;
    final cloudHigh = (profile['highScore'] as num?)?.toInt() ?? 0;

    final mergedCoins = cloudCoins > localCoins ? cloudCoins : localCoins;
    final mergedHigh = cloudHigh > localHighScore ? cloudHigh : localHighScore;

    // Ensure the cloud reflects the merged (best) values.
    if (mergedCoins != cloudCoins) await _player.syncCoins(mergedCoins);
    if (mergedHigh != cloudHigh) await _player.syncHighScore(mergedHigh);

    _initializing = false;
    notifyListeners();
    return (coins: mergedCoins, highScore: mergedHigh);
  }

  Future<UsernameResult> setUsername(String name) async {
    if (uid == null) return UsernameResult.error;
    final result = await _username.change(uid!, name);
    if (result == UsernameResult.success) {
      // Keep leaderboard rows in sync with the chosen name.
      try {
        await _refs.leaderboard.doc(uid!).set(
          {'username': name.trim()},
          SetOptions(merge: true),
        );
        await _refs.leaderboardWeekly.doc(uid!).set(
          {'username': name.trim()},
          SetOptions(merge: true),
        );
        await _refs.leaderboardMonthly.doc(uid!).set(
          {'username': name.trim()},
          SetOptions(merge: true),
        );
      } catch (_) {/* offline-tolerant */}
      notifyListeners();
    }
    return result;
  }

  Future<void> syncCoins(int coins) => _player.syncCoins(coins);

  Future<void> syncInventory({
    required String selectedBird,
    required List<String> ownedBirds,
  }) =>
      _player.syncInventory(selectedBird: selectedBird, ownedBirds: ownedBirds);

  Future<void> syncSettings({
    required bool music,
    required bool sound,
    required bool vibration,
  }) =>
      _player.syncSettings(music: music, sound: sound, vibration: vibration);

  /// Called after a run finishes: updates stats, high score, coins, cloud save,
  /// achievements and submits to the leaderboards.
  Future<void> onRunComplete({
    required int score,
    required int coinsEarned,
    required int totalCoins,
    required int bestScore,
    required DifficultyMode mode,
    required String avatarId,
    required Map<String, bool> achievementsUnlocked,
  }) async {
    if (uid == null) return;
    await _player.recordRun(
      score: score,
      coinsEarned: coinsEarned,
      difficulty: mode.name,
      avatarId: avatarId,
    );
    await _player.syncHighScore(bestScore);
    await _player.syncCoins(totalCoins);
    await _player.syncCloudSave(coins: totalCoins, highScore: bestScore);
    if (achievementsUnlocked.isNotEmpty) {
      await _player.syncAchievements(achievementsUnlocked);
    }
    await _leaderboard.submitScore(
      uid: uid!,
      username: username,
      score: score,
      coins: totalCoins,
      avatar: avatarId,
    );
  }

  /// Claims the daily reward, returning the coins granted (0 if unavailable).
  Future<int> claimDailyReward() async {
    if (uid == null) return 0;
    return _dailyReward.claim(uid!);
  }

  Future<DailyRewardStatus> dailyRewardStatus() async {
    if (uid == null) {
      return const DailyRewardStatus(
        day: 1,
        streak: 0,
        canClaim: false,
        rewardCoins: 0,
        lastClaim: null,
      );
    }
    return _dailyReward.status(uid!);
  }
}
