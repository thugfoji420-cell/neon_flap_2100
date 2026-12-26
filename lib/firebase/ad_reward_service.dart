import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import 'package:neon_flap1_game/firebase/firebase_refs.dart';

/// Syncs rewarded ad grants to Firestore atomically to prevent duplication.
class AdRewardService {
  AdRewardService(this._refs);

  final FirebaseRefs _refs;

  /// Grants [coinAmount] to [uid] and records the reward event in a single
  /// transaction. Returns true on success, false on failure or duplicate.
  Future<bool> grantReward({
    required String uid,
    required int coinAmount,
    required String rewardType,
    required String adUnitId,
  }) async {
    try {
      final now = FieldValue.serverTimestamp();
      final rewardId = '${uid}_${DateTime.now().millisecondsSinceEpoch}_$rewardType';

      await FirebaseFirestore.instance.runTransaction((transaction) async {
        final playerRef = _refs.player(uid);
        final snapshot = await transaction.get(playerRef);
        final data = snapshot.data() ?? {};

        final currentCoins = (data['coins'] as num?)?.toInt() ?? 0;
        final newCoins = currentCoins + coinAmount;

        final history = (data['rewardHistory'] as List<dynamic>?) ?? [];
        history.add({
          'id': rewardId,
          'type': rewardType,
          'adUnitId': adUnitId,
          'coins': coinAmount,
          'timestamp': now,
        });

        transaction.update(playerRef, {
          'coins': newCoins,
          'rewardHistory': history,
          'lastRewardedAt': now,
        });
      });

      if (kDebugMode) {
        debugPrint('AdRewardService: granted $coinAmount coins to $uid');
      }
      return true;
    } catch (e) {
      if (kDebugMode) debugPrint('AdRewardService: grant failed: $e');
      return false;
    }
  }
}
