import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/current_user.dart';
import '../../../core/models/user_profile_type.dart';
import '../../follow/application/follow_providers.dart';
import '../../home/application/home_providers.dart';
import '../../list_detail/application/list_detail_providers.dart';
import '../../notification/application/notification_providers.dart';
import '../../search/application/search_providers.dart';
import '../../user/application/user_providers.dart';
import '../data/block_api.dart';

/// 내가 차단한 회원 목록.
final blockedUsersProvider = FutureProvider.autoDispose<List<UserProfileType>>((
  ref,
) {
  ref.watch(currentUserIdProvider);
  return ref.watch(blockApiProvider).getBlockedUsers();
});

/// 차단·해제. 숨기는 일은 서버가 하므로, 성공하면 차단의 영향을 받는 화면을 모두 다시 읽는다.
class BlockActions {
  const BlockActions(this._ref);

  final Ref _ref;

  Future<void> block(int userId) async {
    await _ref.read(blockApiProvider).block(userId);
    _refresh(userId);
  }

  Future<void> unblock(int userId) async {
    await _ref.read(blockApiProvider).unblock(userId);
    _refresh(userId);
  }

  void _refresh(int userId) {
    // 차단하면 팔로우가 끊기므로 낙관적 팔로우 값을 버리고 서버 값을 쓴다.
    _ref.read(followControllerProvider.notifier).forget(userId);
    _ref
      ..invalidate(blockedUsersProvider)
      ..invalidate(userProvider)
      ..invalidate(userListsProvider)
      ..invalidate(followerListProvider)
      ..invalidate(followingListProvider)
      ..invalidate(homeRecommendedListsProvider)
      ..invalidate(recommendedUsersProvider)
      ..invalidate(recentFeedProvider)
      ..invalidate(followingFeedProvider)
      ..invalidate(searchListsProvider)
      ..invalidate(searchUsersProvider)
      ..invalidate(listDetailProvider)
      ..invalidate(commentsProvider)
      ..invalidate(notificationsProvider)
      ..invalidate(hasNewNotificationProvider);
  }
}

final blockActionsProvider = Provider<BlockActions>(BlockActions.new);
