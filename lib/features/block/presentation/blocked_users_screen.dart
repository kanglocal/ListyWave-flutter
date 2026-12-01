import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../core/l10n/gen/app_localizations.dart';
import '../../../core/theme/colors.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/listy_header.dart';
import '../../../core/widgets/no_data.dart';
import '../../follow/presentation/widgets/user_list.dart';
import '../application/block_providers.dart';
import 'block_dialogs.dart';

/// 설정 → 차단한 사용자. web 에 없는 앱 전용 화면이라 팔로워 목록과 같은 모양을 쓴다.
class BlockedUsersScreen extends ConsumerWidget {
  const BlockedUsersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final state = ref.watch(blockedUsersProvider);
    final users = state.value;
    final Widget body;
    if (users != null) {
      body = users.isEmpty
          ? ListView(children: [NoDataView(message: l10n.block_empty)])
          : ListView.builder(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: users.length,
              itemBuilder: (context, index) {
                final user = users[index];
                return FollowUserTile(
                  user: user,
                  trailing: TextButton(
                    key: Key('blocked.${user.id}.unblock'),
                    onPressed: () => unblockUser(context, userId: user.id),
                    style: TextButton.styleFrom(
                      backgroundColor: AppColors.bggray,
                      foregroundColor: AppColors.gray3,
                    ),
                    child: Text(l10n.block_unblock),
                  ),
                );
              },
            );
    } else if (state.hasError) {
      body = ListView(
        children: [
          ErrorView(
            error: state.error!,
            onRetry: () => ref.invalidate(blockedUsersProvider),
          ),
        ],
      );
    } else {
      body = const Center(child: CircularProgressIndicator());
    }
    return Scaffold(
      appBar: ListyHeader(
        title: l10n.block_title,
        onBack: () =>
            context.canPop() ? context.pop() : context.go(AppRoutes.account),
      ),
      body: body,
    );
  }
}
