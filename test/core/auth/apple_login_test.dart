import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart';
import 'package:listywave_app/app/router.dart';
import 'package:listywave_app/core/auth/apple_sign_in.dart';
import 'package:listywave_app/core/auth/auth_controller.dart';
import 'package:listywave_app/core/auth/login_sheet.dart';

import '../../helpers/login_fixtures.dart';
import '../../helpers/pump_app.dart';

class _FakeApple extends AppleSignInService {
  _FakeApple({this.available = true, this.credential, this.error});

  final bool available;
  final AppleCredential? credential;
  final Exception? error;
  int calls = 0;

  @override
  bool get isAvailable => available;

  @override
  Future<AppleCredential?> signIn() async {
    calls++;
    if (error case final e?) throw e;
    return credential;
  }
}

const _credential = (
  identityToken: 'id-token',
  authorizationCode: 'auth-code',
  nonce: 'raw-nonce',
);

Map<String, Object> _error(String code) => {
  'status': 400,
  'error': 'BAD_REQUEST',
  'code': code,
  'detail': code,
  'message': code,
};

Future<(ProviderContainer, ApiMock, _FakeApple)> _openLogin(
  WidgetTester tester,
  _FakeApple apple, {
  void Function(ApiMock api)? onMock,
}) async {
  late ApiMock api;
  final container = await pumpApp(
    tester,
    overrides: [appleSignInServiceProvider.overrideWithValue(apple)],
    beforePump: (c) {
      api = ApiMock(c);
      onMock?.call(api);
    },
  );
  container.read(routerProvider).push(AppRoutes.login);
  await tester.pumpAndSettle();
  expect(find.byType(LoginSheet), findsOneWidget);
  return (container, api, apple);
}

void main() {
  testWidgets('Apple 로 처음 로그인하면 POST /auth/apple 에 Apple 정보를 보내고 온보딩으로 간다', (
    tester,
  ) async {
    final (container, api, _) = await _openLogin(
      tester,
      _FakeApple(credential: _credential),
      onMock: (api) => api.adapter.onPost(
        '/auth/apple',
        (s) => s.reply(200, loginJson(id: 5, isFirst: true)),
        data: {
          'identityToken': 'id-token',
          'authorizationCode': 'auth-code',
          'nonce': 'raw-nonce',
        },
      ),
    );
    expect(find.text('Apple로 로그인'), findsOneWidget);

    await tester.tap(find.byKey(const Key('login.apple')));
    await tester.pumpAndSettle();

    expect(api.sent('POST', '/auth/apple'), hasLength(1));
    expect(container.read(authControllerProvider), const AuthState.loggedIn(5));
    expect(locationOf(container.read(routerProvider)), AppRoutes.startListy);
  });

  testWidgets('iOS 가 아니면 Apple 버튼이 없다', (tester) async {
    await _openLogin(tester, _FakeApple(available: false));
    expect(find.byKey(const Key('login.apple')), findsNothing);
    expect(find.byKey(const Key('login.kakao')), findsOneWidget);
  });

  testWidgets('Apple 창에서 취소하면 아무 요청도 하지 않는다', (tester) async {
    final (container, api, apple) = await _openLogin(tester, _FakeApple());

    await tester.tap(find.byKey(const Key('login.apple')));
    await tester.pumpAndSettle();

    expect(apple.calls, 1);
    expect(api.sent('POST', '/auth/apple'), isEmpty);
    expect(find.byType(LoginSheet), findsOneWidget);
    expect(container.read(authControllerProvider).status, AuthStatus.loggedOut);
  });

  testWidgets('Apple 창이 실패하면 로그인 실패를 안내한다', (tester) async {
    final (_, api, _) = await _openLogin(
      tester,
      _FakeApple(error: Exception('apple failed')),
    );

    await tester.tap(find.byKey(const Key('login.apple')));
    await tester.pumpAndSettle();

    expect(api.sent('POST', '/auth/apple'), isEmpty);
    expect(find.text('로그인에 실패했어요. 다시 시도해주세요.'), findsOneWidget);
  });

  testWidgets('서버가 토큰을 거절하면 실패를 안내하고, 탈퇴 회원이면 탈퇴 안내로 간다', (tester) async {
    final (container, api, _) = await _openLogin(
      tester,
      _FakeApple(credential: _credential),
      onMock: (api) => api.adapter.onPost(
        '/auth/apple',
        (s) => s.reply(400, _error('INVALID_APPLE_TOKEN')),
        data: Matchers.any,
      ),
    );

    await tester.tap(find.byKey(const Key('login.apple')));
    await tester.pumpAndSettle();
    expect(find.text('로그인에 실패했어요. 다시 시도해주세요.'), findsOneWidget);
    expect(find.byType(LoginSheet), findsOneWidget);

    api.adapter.onPost(
      '/auth/apple',
      (s) => s.reply(400, _error('DELETED_USER_EXCEPTION')),
      data: Matchers.any,
    );
    await tester.tap(find.byKey(const Key('login.apple')));
    await tester.pumpAndSettle();
    expect(
      locationOf(container.read(routerProvider)),
      AppRoutes.withdrawnAccount,
    );
    expect(container.read(authControllerProvider).status, AuthStatus.loggedOut);
  });

  group('AppleSignInService (plugin channel)', () {
    const channel = MethodChannel(
      'com.aboutyou.dart_packages.sign_in_with_apple',
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    void respond(Object? Function(MethodCall call) handler) {
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => handler(call),
      );
    }

    test('원문 nonce 를 돌려주고 Apple 에는 그 sha256 hex 를 보낸다', () async {
      String? sentNonce;
      respond((call) {
        sentNonce = ((call.arguments as List).first as Map)['nonce'] as String?;
        return {
          'type': 'appleid',
          'authorizationCode': 'code',
          'identityToken': 'token',
        };
      });

      final credential = await const AppleSignInService().signIn();

      expect(credential!.identityToken, 'token');
      expect(credential.authorizationCode, 'code');
      expect(
        sentNonce,
        sha256.convert(utf8.encode(credential.nonce)).toString(),
      );
    });

    test('identityToken 이 없으면 Exception 으로 실패한다 (로그인 창이 잡아 안내한다)', () async {
      respond((_) => {'type': 'appleid', 'authorizationCode': 'code'});

      await expectLater(
        const AppleSignInService().signIn(),
        throwsA(isA<AppleSignInFailure>()),
      );
    });

    test('취소하면 null 이다', () async {
      respond(
        (_) => throw PlatformException(
          code: 'authorization-error/canceled',
          message: 'The user canceled the authorization attempt.',
        ),
      );

      expect(await const AppleSignInService().signIn(), isNull);
    });

    test('취소가 아닌 Apple 오류는 그대로 올린다 (로그인 창이 실패를 안내한다)', () async {
      respond(
        (_) => throw PlatformException(
          code: 'authorization-error/unknown',
          message: 'The operation couldn’t be completed. (1000)',
        ),
      );

      await expectLater(
        const AppleSignInService().signIn(),
        throwsA(isA<Exception>()),
      );
    });
  });
}
