import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:listywave_app/app/router.dart';
import 'package:listywave_app/core/auth/login_sheet.dart';
import 'package:listywave_app/features/follow/application/follow_providers.dart';
import 'package:listywave_app/features/list_detail/presentation/list_detail_screen.dart';
import 'package:listywave_app/features/list_detail/presentation/widgets/comments_sheet.dart';

import '../helpers/fixtures.dart';
import '../helpers/pump_app.dart';
import '../helpers/write_api_mocks.dart';

const _blockedToast = '차단했어요.';
const _failedToast = '차단에 실패했어요. 잠시 후 다시 시도해 주세요.';

void _mockBlock(ApiMock api, int userId) =>
    api.adapter.onPost('/blocks/$userId', (s) => s.reply(204, null));

void _mockOther(ApiMock api, {required bool isBlocked}) => api.adapter.onGet(
  '/users/3',
  (s) => s.reply(200, {...fixtureMap('user_other'), 'isBlocked': isBlocked}),
);

Future<(ProviderContainer, ApiMock)> _open(
  WidgetTester tester,
  String location, {
  int? userId = 9,
  void Function(ApiMock api)? onMock,
}) async {
  final (container, api) = await pumpWithApi(
    tester,
    userId: userId,
    onMock: onMock,
  );
  container.read(routerProvider).push(location);
  await settle(tester);
  return (container, api);
}

Future<void> _tap(WidgetTester tester, String key) async {
  final finder = find.byKey(Key(key));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await settle(tester);
}

void main() {
  group('프로필', () {
    testWidgets('더보기 → 차단은 확인을 받아 POST 하고, 팔로우 값을 버리고 목록 대신 안내를 보인다', (
      tester,
    ) async {
      final (container, api) = await _open(
        tester,
        AppRoutes.myList('3'),
        onMock: (api) {
          _mockBlock(api, 3);
          api.adapter.onPost('/follow/3', (s) => s.reply(204, null));
        },
      );
      await _tap(tester, 'follow.3');
      expect(container.read(followControllerProvider), {3: true});

      await _tap(tester, 'userProfile.more');
      await _tap(tester, 'userProfile.block');
      expect(find.text('서핑하는개발자님을 차단할까요?'), findsOneWidget);
      expect(writesOf(api), ['POST /follow/3']);

      _mockOther(api, isBlocked: true);
      await _tap(tester, 'confirmDialog.confirm');

      expect(writesOf(api), ['POST /follow/3', 'POST /blocks/3']);
      expect(find.text(_blockedToast), findsOneWidget);
      expect(find.text('차단한 사용자예요.'), findsOneWidget);
      expect(find.byKey(const Key('follow.3')), findsNothing);
      expect(container.read(followControllerProvider), isEmpty);
    });

    testWidgets('취소하면 차단하지 않는다', (tester) async {
      final (_, api) = await _open(tester, AppRoutes.myList('3'));
      await _tap(tester, 'userProfile.more');
      await _tap(tester, 'userProfile.block');
      await _tap(tester, 'confirmDialog.cancel');
      expect(writesOf(api), isEmpty);
    });

    testWidgets('차단이 실패하면 안내하고 프로필은 그대로다', (tester) async {
      await _open(
        tester,
        AppRoutes.myList('3'),
        onMock: (api) => api.adapter.onPost(
          '/blocks/3',
          (s) => s.reply(500, serverErrorBody()),
        ),
      );
      await _tap(tester, 'userProfile.more');
      await _tap(tester, 'userProfile.block');
      await _tap(tester, 'confirmDialog.confirm');
      expect(find.text(_failedToast), findsOneWidget);
      expect(find.byKey(const Key('follow.3')), findsOneWidget);
    });

    testWidgets('차단한 사용자의 프로필에서 해제하면 다시 보인다', (tester) async {
      final (_, api) = await _open(
        tester,
        AppRoutes.myList('3'),
        onMock: (api) {
          _mockOther(api, isBlocked: true);
          api.adapter.onDelete('/blocks/3', (s) => s.reply(204, null));
        },
      );
      expect(find.text('차단한 사용자예요.'), findsOneWidget);

      _mockOther(api, isBlocked: false);
      await tester.tap(find.text('차단 해제'));
      await settle(tester);

      expect(writesOf(api), ['DELETE /blocks/3']);
      expect(find.text('차단한 사용자예요.'), findsNothing);
      expect(find.byKey(const Key('follow.3')), findsOneWidget);
    });

    testWidgets('비로그인이면 로그인 sheet 를 띄우고 차단하지 않는다', (tester) async {
      final (_, api) = await _open(tester, AppRoutes.myList('3'), userId: null);
      await _tap(tester, 'userProfile.more');
      await _tap(tester, 'userProfile.block');
      expect(find.byType(LoginSheet), findsOneWidget);
      expect(writesOf(api), isEmpty);
    });

    testWidgets('내 프로필에는 더보기가 없다', (tester) async {
      await _open(tester, AppRoutes.myList('9'));
      expect(find.byKey(const Key('userProfile.more')), findsNothing);
    });
  });

  group('리스트 상세', () {
    testWidgets('더보기 → 작성자 차단하기는 차단하고 상세를 닫는다', (tester) async {
      final (_, api) = await _open(
        tester,
        AppRoutes.listDetail('7'),
        onMock: (api) => _mockBlock(api, 3),
      );
      await _tap(tester, 'listFooter.more');
      await _tap(tester, 'etc.block');
      await _tap(tester, 'confirmDialog.confirm');

      expect(writesOf(api), ['POST /blocks/3']);
      expect(find.byType(ListDetailScreen), findsNothing);
      expect(find.text(_blockedToast), findsOneWidget);
    });

    testWidgets('내 리스트에는 작성자 차단하기가 없다', (tester) async {
      await _open(tester, AppRoutes.listDetail('7'), userId: 3);
      await _tap(tester, 'listFooter.more');
      expect(find.byKey(const Key('etc.block')), findsNothing);
    });
  });

  testWidgets('댓글: 남의 댓글을 차단하면 댓글을 다시 읽고 댓글 sheet 위에 안내한다', (tester) async {
    final comment = (fixtureMap('comments')['comments'] as List)
        .cast<Map<String, dynamic>>()
        .firstWhere((c) => c['isDeleted'] != true && c['userId'] != 9);
    final writer = comment['userId'] as int;
    final (_, api) = await _open(
      tester,
      AppRoutes.listDetail('7'),
      onMock: (api) => _mockBlock(api, writer),
    );
    await _tap(tester, 'listDetail.comments');
    final before = api.sent('GET', '/lists/7/comments').length;

    await _tap(tester, 'comment.${comment['id']}.block');
    await _tap(tester, 'confirmDialog.confirm');

    expect(writesOf(api), ['POST /blocks/$writer']);
    expect(api.sent('GET', '/lists/7/comments').length, greaterThan(before));
    expect(find.text(_blockedToast).hitTestable(), findsOneWidget);
  });

  testWidgets('댓글: 리스트 주인을 답글에서 차단하면 댓글 sheet 와 상세를 닫고 안내한다', (tester) async {
    // list 7 의 주인은 3 이고, 댓글 33 의 답글 71 을 3 이 썼다.
    final (_, api) = await _open(
      tester,
      AppRoutes.listDetail('7'),
      onMock: (api) => _mockBlock(api, 3),
    );
    await _tap(tester, 'listDetail.comments');
    await _tap(tester, 'comment.33.showReplies');

    await _tap(tester, 'reply.71.block');
    await _tap(tester, 'confirmDialog.confirm');

    expect(writesOf(api), ['POST /blocks/3']);
    expect(find.byType(CommentsSheet), findsNothing);
    expect(find.byType(ListDetailScreen), findsNothing);
    expect(find.text(_blockedToast).hitTestable(), findsOneWidget);
  });

  testWidgets('차단 해제를 연타해도 요청은 한 번만 보낸다', (tester) async {
    final (_, api) = await _open(
      tester,
      AppRoutes.account,
      onMock: (api) {
        api.adapter.onGet(
          '/blocks',
          (s) => s.reply(200, [
            {'id': 3, 'nickname': '서핑하는개발자', 'profileImageUrl': null},
          ]),
        );
        api.adapter.onDelete(
          '/blocks/3',
          (s) => s.reply(204, null, delay: const Duration(milliseconds: 300)),
        );
      },
    );
    await _tap(tester, 'account.blocks');

    final unblock = find.byKey(const Key('blocked.3.unblock'));
    await tester.tap(unblock);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(unblock);
    await settle(tester);

    expect(writesOf(api), ['DELETE /blocks/3']);
    expect(find.text('차단을 해제했어요.'), findsOneWidget);
  });

  testWidgets('설정 → 차단한 사용자: 목록을 보이고 해제하면 다시 읽어 빈 안내를 보인다', (tester) async {
    void mockList(ApiMock api, List<Object> users) =>
        api.adapter.onGet('/blocks', (s) => s.reply(200, users));
    final (_, api) = await _open(
      tester,
      AppRoutes.account,
      onMock: (api) {
        mockList(api, [
          {'id': 3, 'nickname': '서핑하는개발자', 'profileImageUrl': null},
        ]);
        api.adapter.onDelete('/blocks/3', (s) => s.reply(204, null));
      },
    );
    await _tap(tester, 'account.blocks');
    expect(find.text('서핑하는개발자'), findsOneWidget);

    mockList(api, []);
    await _tap(tester, 'blocked.3.unblock');

    expect(writesOf(api), ['DELETE /blocks/3']);
    expect(find.text('차단한 사용자가 없어요.'), findsOneWidget);
    expect(find.text('차단을 해제했어요.'), findsOneWidget);
  });
}
