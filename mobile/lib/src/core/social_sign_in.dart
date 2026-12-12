import 'package:flutter/foundation.dart';

import 'package:google_sign_in/google_sign_in.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

/// Getting an identity token from Apple or Google.
///
/// The token is the only thing that leaves here. It is not trusted on this
/// side — the API verifies it against the provider's published keys before it
/// means anything — so the job of this file is narrow: run the provider's
/// flow, hand back the token, and turn provider failures into a sentence the
/// person can act on.
class SocialSignInResult {
  const SocialSignInResult({required this.idToken, this.fullName});

  final String idToken;

  /// Apple sends a name only on the very first authorisation, and sends it
  /// beside the token rather than inside it. Missing it here means the account
  /// keeps whatever name it already had.
  final String? fullName;
}

class SocialSignInCancelled implements Exception {}

class SocialSignInFailure implements Exception {
  SocialSignInFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

class SocialSignIn {
  const SocialSignIn._();

  /// Sign in with Apple only exists on Apple platforms, so the button is
  /// hidden elsewhere rather than shown and then failing.
  static bool get appleAvailable =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS);

  static Future<SocialSignInResult> apple() async {
    try {
      final credential = await SignInWithApple.getAppleIDCredential(
        scopes: [
          AppleIDAuthorizationScopes.email,
          AppleIDAuthorizationScopes.fullName,
        ],
      );
      final token = credential.identityToken;
      if (token == null || token.isEmpty) {
        throw SocialSignInFailure('Apple did not return a sign-in token.');
      }
      final name = [
        credential.givenName,
        credential.familyName,
      ].whereType<String>().where((p) => p.isNotEmpty).join(' ');
      return SocialSignInResult(
        idToken: token,
        fullName: name.isEmpty ? null : name,
      );
    } on SignInWithAppleAuthorizationException catch (e) {
      if (e.code == AuthorizationErrorCode.canceled) {
        throw SocialSignInCancelled();
      }
      throw SocialSignInFailure('Apple could not complete that sign-in.');
    }
  }

  static Future<SocialSignInResult> google() async {
    // `email` is enough: the API only needs the token's identity claims.
    final google = GoogleSignIn(scopes: const ['email']);
    try {
      final account = await google.signIn();
      if (account == null) throw SocialSignInCancelled();

      final auth = await account.authentication;
      final token = auth.idToken;
      if (token == null || token.isEmpty) {
        // Almost always a missing client id: without one Google signs the
        // person in but has no audience to mint an identity token for.
        throw SocialSignInFailure(
          'Google sign-in is not finished being set up for this app.',
        );
      }
      return SocialSignInResult(idToken: token, fullName: account.displayName);
    } on SocialSignInCancelled {
      rethrow;
    } catch (e) {
      throw SocialSignInFailure('Google could not complete that sign-in.');
    }
  }
}
