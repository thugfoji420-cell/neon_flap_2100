import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import 'package:neon_flap1_game/firebase/firebase_refs.dart';

/// Data layer for the username (callsign) system.
///
/// Two documents back a callsign:
///   players/{uid}        - { username, usernameLower, ... }
///   usernames/{lower}    - { uid, createdAt }   // uniqueness index only
///
/// All multi-document mutations use a [WriteBatch] so the profile update and
/// the uniqueness record stay consistent. `claim` reserves the name before
/// writing the profile; `release`/`change` remove the old index entry.
class UsernameRepository {
  UsernameRepository(this._refs);

  final FirebaseRefs _refs;

  DocumentReference<Map<String, dynamic>> _usernameDoc(String lower) =>
      _refs.usernames.doc(lower);

  /// Returns true when [lower] is already taken by a *different* uid.
  /// A doc that points back to [uid] is considered available (their own name).
  Future<bool> isTaken(String lower, {required String uid}) async {
    final snap = await _usernameDoc(lower).get();
    if (!snap.exists) return false;
    final owner = snap.data()?['uid'] as String?;
    return owner != uid;
  }

  /// Reserves [lower] -> [uid] and writes the display name onto the profile in
  /// a single batched commit. Returns false if the name was taken concurrently.
  ///
  /// [previousLower] (if provided) is deleted in the same batch so a rename
  /// cannot temporarily hold two names.
  Future<bool> claim({
    required String uid,
    required String display,
    required String lower,
    String? previousLower,
  }) async {
    final batch = _refs.db.batch();

    batch.set(
      _usernameDoc(lower),
      {'uid': uid, 'createdAt': FieldValue.serverTimestamp()},
    );
    batch.set(
      _refs.player(uid),
      {
        'username': display,
        'usernameLower': lower,
        'lastLogin': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
    if (previousLower != null && previousLower != lower) {
      batch.delete(_usernameDoc(previousLower));
    }

    try {
      await batch.commit();
      return true;
    } on FirebaseException catch (e) {
      // A conflicting create (same doc id) aborts the whole batch.
      if (kDebugMode) debugPrint('UsernameRepository.claim failed: $e');
      return false;
    }
  }

  /// Releases a previously held username (used for rollback).
  Future<void> release(String lower, {String? expectedUid}) async {
    try {
      final doc = await _usernameDoc(lower).get();
      if (!doc.exists) return;
      if (expectedUid == null || doc.data()?['uid'] == expectedUid) {
        await doc.reference.delete();
      }
    } catch (e) {
      if (kDebugMode) debugPrint('UsernameRepository.release failed: $e');
    }
  }

  /// Reads the current display name for [uid] (or null).
  Future<String?> currentUsername(String uid) async {
    final snap = await _refs.player(uid).get();
    final data = snap.data();
    return (data?['username'] as String?)?.trim();
  }

  /// Reads the current lowercased name for [uid] (or null).
  Future<String?> currentLower(String uid) async {
    final snap = await _refs.player(uid).get();
    final data = snap.data();
    final v = data?['usernameLower'] as String?;
    return v?.trim();
  }
}
