import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

/// Apple 이 준 로그인 정보. backend `POST /auth/apple` 에 그대로 보낸다.
typedef AppleCredential = ({
  String identityToken,
  String? authorizationCode,
  String nonce,
});

/// Sign in with Apple (App Store 심사 4.8). web 에 없는 앱 기능이고 iOS 에서만 보인다.
///
/// nonce 는 원문을 backend 에 보내고 SHA-256 은 Apple 에 보낸다. backend 는 identity token 의
/// nonce 가 원문의 SHA-256 인지 확인해 다른 곳에서 가져온 토큰을 막는다.
class AppleSignInService {
  const AppleSignInService();

  bool get isAvailable =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  /// 사용자가 취소하면 null 이다.
  Future<AppleCredential?> signIn() async {
    final nonce = _randomNonce();
    try {
      final credential = await SignInWithApple.getAppleIDCredential(
        scopes: [AppleIDAuthorizationScopes.email],
        nonce: sha256.convert(utf8.encode(nonce)).toString(),
      );
      final token = credential.identityToken;
      if (token == null) {
        // Error 가 아니라 Exception 이어야 로그인 창이 "로그인 실패" 로 안내한다
        throw const AppleSignInFailure('identityToken 이 없다');
      }
      return (
        identityToken: token,
        authorizationCode: credential.authorizationCode,
        nonce: nonce,
      );
    } on SignInWithAppleAuthorizationException catch (e) {
      if (e.code == AuthorizationErrorCode.canceled) return null;
      rethrow;
    }
  }

  static String _randomNonce() {
    final random = Random.secure();
    return base64UrlEncode(List.generate(32, (_) => random.nextInt(256)));
  }
}

/// Apple 이 로그인 정보를 주지 않았을 때 (취소가 아닌 실패)
class AppleSignInFailure implements Exception {
  const AppleSignInFailure(this.message);

  final String message;

  @override
  String toString() => 'AppleSignInFailure: $message';
}

final appleSignInServiceProvider = Provider<AppleSignInService>(
  (ref) => const AppleSignInService(),
);
