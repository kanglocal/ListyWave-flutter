import 'package:flutter/material.dart';

import 'package:go_router/go_router.dart';
import 'package:skeletonizer/skeletonizer.dart';

import '../../../../app/router.dart';
import '../../../../core/l10n/gen/app_localizations.dart';
import '../../../../core/models/user_profile_type.dart';
import '../../../../core/theme/colors.dart';
import '../../../../core/theme/typography.dart';
import '../../../../core/widgets/error_view.dart';
import '../../../../core/widgets/no_data.dart';
import '../../../../core/widgets/user_profile_image.dart';
import '../../../../core/widgets/listy_header.dart';

/// web `user/[userId]/(follow)/_components/UserList.tsx` + followers/followings page.
/// [trailingBuilder] 는 사용자마다 오른쪽에 붙일 버튼 (팔로워 삭제, 팔로우) 이다.
class FollowUserListScaffold extends StatelessWidget {
  const FollowUserListScaffold({
    super.key,
    required this.title,
    required this.userId,
    required this.users,
    required this.emptyMessage,
    required this.onRetry,
    this.trailingBuilder,
  });

  final String title;
  final String userId;
  final FollowUsersValue users;
  final String emptyMessage;
  final VoidCallback onRetry;
  final Widget Function(UserProfileType user)? trailingBuilder;

  @override
  Widget build(BuildContext context) {
    final Widget body = switch (users) {
      (users: final list?, error: _) when list.isEmpty => ListView(
        padding: _listPadding,
        children: [
          _FollowCard(children: [NoDataView(message: emptyMessage)]),
        ],
      ),
      (users: final list?, error: _) => ListView(
        key: const Key('follow.list'),
        padding: _listPadding,
        children: [
          _FollowCard(
            children: [
              for (final user in list)
                FollowUserTile(
                  user: user,
                  trailing: trailingBuilder?.call(user),
                ),
            ],
          ),
        ],
      ),
      (users: null, error: final error?) => ListView(
        children: [ErrorView(error: error, onRetry: onRetry)],
      ),
      _ => Skeletonizer(
        child: ListView(
          padding: _listPadding,
          children: [
            _FollowCard(
              children: [
                for (var i = 0; i < 6; i++)
                  FollowUserTile(
                    user: UserProfileType(
                      id: i,
                      profileImageUrl: null,
                      nickname: 'nickname',
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    };
    return Scaffold(
      appBar: ListyHeader(
        title: title,
        // web 은 뒤로가기를 누르면 그 사용자의 마이리스트로 간다.
        onBack: () => context.canPop()
            ? context.pop()
            : context.go(AppRoutes.myList(userId)),
      ),
      body: body,
    );
  }
}

/// 화면이 그릴 값: 목록(받았으면) 과 오류(실패했으면).
typedef FollowUsersValue = ({List<UserProfileType>? users, Object? error});

/// web `UserList.css.ts` container: 흰 카드, 바깥 8 16, 안 12, radius 20, 항목 사이 16.
const _listPadding = EdgeInsets.symmetric(horizontal: 16, vertical: 8);

class _FollowCard extends StatelessWidget {
  const _FollowCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) const SizedBox(height: 16),
              children[i],
            ],
          ],
        ),
      ),
    );
  }
}

/// web `UserItem`: 40 프로필 + 12 + 닉네임 BodyBold, 오른쪽 버튼.
class FollowUserTile extends StatelessWidget {
  const FollowUserTile({super.key, required this.user, this.trailing});

  final UserProfileType user;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Row(
      children: [
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => context.push(AppRoutes.myList('${user.id}')),
            child: Row(
              children: [
                UserProfileImage(
                  src: user.profileImageUrl,
                  size: 40,
                  semanticLabel: l10n.user_profileImageAlt,
                ),
                const SizedBox(width: 12),
                Flexible(
                  child: Text(
                    user.nickname,
                    style: context.typo.bodyBold,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
        ?trailing,
      ],
    );
  }
}
