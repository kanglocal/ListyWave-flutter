import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/require_login.dart';
import '../../../core/l10n/gen/app_localizations.dart';
import '../../../core/widgets/confirm_dialog.dart';
import '../../../core/widgets/toast.dart';
import '../application/block_providers.dart';

/// 확인을 받고 차단한다. 차단했으면 true. 비로그인이면 로그인 sheet 를 띄운다.
/// 안내는 [context] 화면 (댓글 sheet 등) 위에 띄운다.
Future<bool> confirmBlock(
  BuildContext context, {
  required int userId,
  required String nickname,
}) async {
  if (requireLogin(context) == null) return false;
  final l10n = AppLocalizations.of(context);
  final actions = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(blockActionsProvider);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final confirmed = await showConfirmDialog(
    context,
    message: l10n.block_confirm(nickname),
    description: l10n.block_confirmDescription,
    confirmLabel: l10n.block_button,
  );
  if (!confirmed) return false;
  return _run(
    userId,
    () => actions.block(userId),
    messenger,
    success: l10n.toast_blocked,
    failed: l10n.toast_blockFailed,
  );
}

/// 확인 없이 차단을 푼다. 풀었으면 true.
Future<bool> unblockUser(BuildContext context, {required int userId}) {
  final l10n = AppLocalizations.of(context);
  final actions = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(blockActionsProvider);
  return _run(
    userId,
    () => actions.unblock(userId),
    ScaffoldMessenger.maybeOf(context),
    success: l10n.toast_unblocked,
    failed: l10n.toast_unblockFailed,
  );
}

/// 차단·해제 요청이 진행 중인 사용자. 버튼을 연타해도 요청과 안내는 한 번만 나간다.
final Set<int> _pending = {};

Future<bool> _run(
  int userId,
  Future<void> Function() action,
  ScaffoldMessengerState? messenger, {
  required String success,
  required String failed,
}) async {
  if (!_pending.add(userId)) return false;
  void toast(String message) {
    if (messenger == null || messenger.mounted) {
      showToastOn(messenger, message);
    }
  }

  try {
    await action();
  } on Exception {
    toast(failed);
    return false;
  } finally {
    _pending.remove(userId);
  }
  toast(success);
  return true;
}
