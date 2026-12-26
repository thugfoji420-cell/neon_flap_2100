import 'package:flutter/foundation.dart';

import 'package:neon_flap1_game/firebase/firebase_refs.dart';
import 'package:neon_flap1_game/firebase/username_repository.dart';
import 'package:neon_flap1_game/firebase/username_validator.dart';

/// Result of a username claim / change attempt.
enum UsernameResult {
  /// Successfully saved.
  success,

  /// Local validation failed (too short, bad characters, blocked word, ...).
  invalid,

  /// The callsign is already taken by another player.
  taken,

  /// A network / Firestore error prevented the change. Safe to retry.
  error,
}

/// Orchestrates the callsign lifecycle: validation, uniqueness checks, claiming
/// (first launch) and changing (settings), with batched writes and rollback.
///
/// The service is offline-tolerant: if Firestore is unreachable the failure is
/// reported as [UsernameResult.error] and nothing is partially written. It
/// never throws into the UI.
class UsernameService {
  UsernameService(FirebaseRefs refs, {UsernameValidator? validator})
      : _repository = UsernameRepository(refs),
        _validator = validator ?? UsernameValidator();

  final UsernameRepository _repository;
  final UsernameValidator _validator;

  UsernameValidator get validator => _validator;

  /// Validates [value] locally (no network).
  String? validateFormat(String value) => _validator.validate(value);

  /// Lowercase key used for storage / uniqueness.
  String toLookupKey(String value) => _validator.toLookupKey(value);

  /// Claims a callsign for the first time. On success the username is live in
  /// both `players/{uid}` and `usernames/{lower}`.
  Future<UsernameResult> claim(String uid, String value) async {
    final error = _validator.validate(value);
    if (error != null) return UsernameResult.invalid;

    final display = value.trim();
    final lower = _validator.toLookupKey(value);

    final taken = await _safe(() => _repository.isTaken(lower, uid: uid));
    if (taken == null) return UsernameResult.error; // network failure
    if (taken) return UsernameResult.taken;

    final ok = await _safe(() => _repository.claim(
          uid: uid,
          display: display,
          lower: lower,
        ));
    if (ok != true) return UsernameResult.error;
    return UsernameResult.success;
  }

  /// Changes an existing callsign. Performs the rename in one batch and rolls
  /// back the new uniqueness record if the profile write in that same batch
  /// fails (batches are atomic, so a partial state is impossible; the explicit
  /// rollback path guards against the rare case where we optimistically update
  /// local state before confirming).
  Future<UsernameResult> change(String uid, String value) async {
    final error = _validator.validate(value);
    if (error != null) return UsernameResult.invalid;

    final display = value.trim();
    final lower = _validator.toLookupKey(value);

    final previousLower = await _safe(() => _repository.currentLower(uid));
    // No-op if unchanged.
    if (previousLower != null && previousLower == lower) {
      return UsernameResult.success;
    }

    final taken = await _safe(() => _repository.isTaken(lower, uid: uid));
    if (taken == null) return UsernameResult.error;
    if (taken) return UsernameResult.taken;

    final ok = await _safe(() => _repository.claim(
          uid: uid,
          display: display,
          lower: lower,
          previousLower: previousLower,
        ));
    if (ok != true) return UsernameResult.error;
    return UsernameResult.success;
  }

  /// Runs [fn] and returns null on any error instead of throwing, so the UI
  /// can treat null as "offline / retry".
  static Future<T?> _safe<T>(Future<T> Function() fn) async {
    try {
      return await fn();
    } catch (e) {
      if (kDebugMode) debugPrint('UsernameService: network error: $e');
      return null;
    }
  }
}
