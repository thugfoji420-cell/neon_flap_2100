import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

/// Thin wrapper around [FirebaseAuth].
///
/// The game starts every player as an anonymous user so progress can sync to
/// the cloud with zero friction. The structure here is intentionally ready for
/// a future "link with Google" flow (see [linkWithCredential]) so an anonymous
/// account can be upgraded without losing progress.
class AuthService extends ChangeNotifier {
  AuthService(this._auth);

  final FirebaseAuth _auth;

  User? _user;
  String? _error;

  User? get user => _user;
  String? get uid => _user?.uid;
  bool get isSignedIn => _user != null;
  bool get isAnonymous => _user?.isAnonymous ?? true;
  String? get error => _error;

  /// Signs the player in anonymously if they are not already signed in.
  /// Never throws: a failure simply leaves [uid] null so the game keeps working
  /// fully offline against local storage.
  Future<User?> ensureSignedIn() async {
    _user = _auth.currentUser;
    if (_user == null) {
      try {
        final credential = await _auth.signInAnonymously();
        _user = credential.user;
        _error = null;
      } catch (e) {
        _error = e.toString();
        if (kDebugMode) {
          debugPrint('AuthService: anonymous sign-in failed: $e');
        }
      }
    }
    notifyListeners();
    return _user;
  }

  /// Upgrades the current anonymous account to a permanent one (e.g. Google).
  /// Kept for the future "restore on a new device" flow. Returns the linked
  /// user or null on failure.
  Future<User?> linkWithCredential(AuthCredential credential) async {
    if (_user == null) return null;
    try {
      final result = await _user!.linkWithCredential(credential);
      _user = result.user;
      _error = null;
      notifyListeners();
      return _user;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return null;
    }
  }
}
