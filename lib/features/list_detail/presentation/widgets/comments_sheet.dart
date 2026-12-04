import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:skeletonizer/skeletonizer.dart';

import '../../../../app/router.dart';
import '../../../../core/auth/current_user.dart';
import '../../../../core/auth/require_login.dart';
import '../../../../core/l10n/gen/app_localizations.dart';
import '../../../../core/models/comment_type.dart';
import '../../../../core/theme/colors.dart';
import '../../../../core/theme/typography.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/confirm_dialog.dart';
import '../../../../core/widgets/error_view.dart';
import '../../../../core/widgets/infinite_scroll.dart';
import '../../../../core/widgets/toast.dart';
import '../../../../core/widgets/user_profile_image.dart';
import '../../../block/presentation/block_dialogs.dart';
import '../../../report/data/report_api.dart';
import '../../../report/presentation/report_sheet.dart';
import '../../application/list_detail_providers.dart';

/// web 리스트 상세의 전체 댓글 bottom sheet (`Comments.tsx` + `CommentForm.tsx`).
/// 댓글 창에서 리스트 주인을 차단하면 창을 닫고 true 를 돌려준다 (리스트 화면도 닫아야 한다).
Future<bool> showCommentsSheet(
  BuildContext context, {
  required int listId,
}) async =>
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => Padding(
        // 키보드가 올라오면 입력창이 가려지지 않게 올린다.
        padding: EdgeInsets.fromLTRB(
          0,
          0,
          0,
          MediaQuery.viewInsetsOf(sheetContext).bottom,
        ),
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.8,
          maxChildSize: 0.95,
          builder: (context, controller) => SheetToastHost(
            child: CommentsSheet(listId: listId, scrollController: controller),
          ),
        ),
      ),
    ) ??
    false;

/// 댓글 입력창이 지금 하는 일. web `useComment` store (status, commentId, replyId) 를 합친 것.
sealed class _ComposerMode {
  const _ComposerMode();
}

class _NewComment extends _ComposerMode {
  const _NewComment();
}

class _NewReply extends _ComposerMode {
  const _NewReply(this.comment, this.nickname);

  final CommentType comment;

  /// 답글 대상 표시 (`@nickname 님에게 남긴 답글`).
  final String nickname;
}

class _EditComment extends _ComposerMode {
  const _EditComment(this.comment);

  final CommentType comment;
}

class _EditReply extends _ComposerMode {
  const _EditReply(this.reply);

  final ReplyType reply;
}

/// 댓글/답글 하나에 대한 동작 (작성자 본인만 수정/삭제).
class CommentActions {
  const CommentActions({
    required this.currentUserId,
    required this.onReply,
    required this.onEditComment,
    required this.onDeleteComment,
    required this.onEditReply,
    required this.onDeleteReply,
    this.onBlocked,
  });

  final int? currentUserId;

  /// 댓글에 답글 달기. 답글의 답글이면 [reply] 의 작성자를 멘션한다.
  final void Function(CommentType comment, ReplyType? reply) onReply;
  final void Function(CommentType comment) onEditComment;
  final void Function(CommentType comment) onDeleteComment;
  final void Function(ReplyType reply) onEditReply;
  final void Function(ReplyType reply) onDeleteReply;

  /// 댓글·답글 작성자를 차단한 뒤 불린다.
  final void Function(int userId)? onBlocked;
}

class CommentsSheet extends ConsumerStatefulWidget {
  const CommentsSheet({
    super.key,
    required this.listId,
    required this.scrollController,
  });

  final int listId;
  final ScrollController scrollController;

  @override
  ConsumerState<CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends ConsumerState<CommentsSheet> {
  int? _ownerId;
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  _ComposerMode _mode = const _NewComment();

  /// 멘션 후보 (userId → nickname). 보낼 때 내용에 `@nickname` 이 남아 있는 사람만 보낸다.
  Map<int, String> _mentionCandidates = {};
  bool _sending = false;

  /// 이 댓글은 답글을 펼친 채로 둔다 (답글을 달거나 고친 뒤).
  final Set<int> _openedReplies = {};

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  CommentsNotifier get _notifier =>
      ref.read(commentsProvider(widget.listId).notifier);

  void _setMode(
    _ComposerMode mode, {
    String text = '',
    Map<int, String> mentions = const {},
  }) {
    setState(() {
      _mode = mode;
      _mentionCandidates = {...mentions};
    });
    _controller
      ..text = text
      ..selection = TextSelection.collapsed(offset: text.length);
    if (mode is! _NewComment) _focusNode.requestFocus();
  }

  void _reset() => _setMode(const _NewComment());

  List<int> _mentionIds(String content) => [
    for (final MapEntry(key: id, value: nickname) in _mentionCandidates.entries)
      if (content.contains('@$nickname')) id,
  ];

  Future<void> _submit() async {
    final content = _controller.text.trim();
    if (content.isEmpty || _sending) return;
    if (requireLogin(context) == null) return;
    final l10n = AppLocalizations.of(context);
    final mentions = _mentionIds(content);
    setState(() => _sending = true);
    try {
      switch (_mode) {
        case _NewComment():
          await _notifier.createComment(content, mentions);
        case _NewReply(:final comment):
          await _notifier.createReply(comment.id, content, mentions);
          _openedReplies.add(comment.id);
        case _EditComment(:final comment):
          await _notifier.updateComment(comment.id, content, mentions);
        case _EditReply(:final reply):
          await _notifier.updateReply(
            reply.commentId,
            reply.id,
            content,
            mentions,
          );
          _openedReplies.add(reply.commentId);
      }
      if (mounted) _reset();
    } on Exception {
      if (mounted) showToast(context, l10n.toast_commentFailed);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _delete(Future<void> Function() request) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showConfirmDialog(
      context,
      message: l10n.comment_deleteConfirm,
      confirmLabel: l10n.common_delete,
    );
    if (!confirmed) return;
    try {
      await request();
    } on Exception {
      if (mounted) showToast(context, l10n.toast_commentFailed);
    }
  }

  /// 리스트 주인을 차단했으면 창을 닫는다 (리스트 화면은 [showCommentsSheet] 를 부른 쪽이 닫는다).
  void _onBlocked(int userId) {
    if (!mounted) return;
    if (userId == _ownerId) Navigator.of(context).pop(true);
  }

  void _onReply(CommentType comment, ReplyType? reply) {
    if (requireLogin(context) == null) return;
    final me = ref.read(currentUserIdProvider);
    // 답글의 답글은 그 답글 작성자를 멘션한다 (backend `mentionIds`).
    if (reply != null && reply.userId != me) {
      _setMode(
        _NewReply(comment, reply.userNickname),
        text: '@${reply.userNickname} ',
        mentions: {reply.userId: reply.userNickname},
      );
    } else {
      _setMode(_NewReply(comment, comment.userNickname));
    }
  }

  void _onEditComment(CommentType comment) => _setMode(
    _EditComment(comment),
    text: comment.content,
    mentions: {for (final m in comment.mentions) m.userId: m.userNickname},
  );

  void _onEditReply(ReplyType reply) => _setMode(
    _EditReply(reply),
    text: reply.content,
    mentions: {for (final m in reply.mentions) m.userId: m.userNickname},
  );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final provider = commentsProvider(widget.listId);
    final state = ref.watch(provider);
    final page = state.value;
    final userId = ref.watch(currentUserIdProvider);
    // 차단 직후 리스트 상세가 다시 읽히는 동안에도 주인을 알도록 마지막 값을 둔다.
    _ownerId =
        ref.watch(listDetailProvider(widget.listId)).value?.ownerId ?? _ownerId;
    final actions = CommentActions(
      currentUserId: userId,
      onReply: _onReply,
      onEditComment: _onEditComment,
      onDeleteComment: (c) => _delete(() => _notifier.deleteComment(c.id)),
      onEditReply: _onEditReply,
      onDeleteReply: (r) =>
          _delete(() => _notifier.deleteReply(r.commentId, r.id)),
      onBlocked: _onBlocked,
    );

    final List<Widget> slivers;
    if (page == null && state.hasError) {
      slivers = [
        SliverToBoxAdapter(
          child: ErrorView(
            error: state.error!,
            onRetry: () => ref.invalidate(provider),
          ),
        ),
      ];
    } else if (page == null) {
      slivers = [
        SliverToBoxAdapter(
          child: Skeletonizer(
            child: Column(
              children: [
                for (var i = 0; i < 3; i++)
                  const CommentTile(comment: _skeleton),
              ],
            ),
          ),
        ),
      ];
    } else {
      slivers = [
        SliverList.builder(
          itemCount: page.items.length,
          itemBuilder: (context, index) {
            final comment = page.items[index];
            return CommentTile(
              key: ValueKey('comment.${comment.id}'),
              comment: comment,
              actions: actions,
              initiallyOpened: _openedReplies.contains(comment.id),
            );
          },
        ),
        if (page.isLoadingMore)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator()),
            ),
          ),
        if (page.loadMoreError != null)
          SliverToBoxAdapter(
            child: ErrorView(
              error: page.loadMoreError!,
              onRetry: () => ref.read(provider.notifier).loadMore(),
            ),
          ),
      ];
    }

    return Column(
      children: [
        Expanded(
          child: InfiniteScroll(
            canLoadMore:
                page != null &&
                page.hasNext &&
                !page.isLoadingMore &&
                page.loadMoreError == null,
            onLoadMore: () => ref.read(provider.notifier).loadMore(),
            child: CustomScrollView(
              key: const Key('comments.list'),
              controller: widget.scrollController,
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
                    child: Row(
                      children: [
                        Text(
                          l10n.comment_comment,
                          style: context.typo.subtitle,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          l10n.comment_count(page?.totalCount ?? 0),
                          style: context.typo.label.copyWith(
                            color: AppColors.gray,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                  sliver: SliverMainAxisGroup(slivers: slivers),
                ),
              ],
            ),
          ),
        ),
        _Composer(
          controller: _controller,
          focusNode: _focusNode,
          mode: _mode,
          isLoggedIn: userId != null,
          sending: _sending,
          onSubmit: _submit,
          onCancel: _reset,
        ),
      ],
    );
  }
}

/// web `CommentForm.tsx`. 비로그인이면 읽기 전용이고 누르면 로그인 sheet 를 띄운다.
class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.focusNode,
    required this.mode,
    required this.isLoggedIn,
    required this.sending,
    required this.onSubmit,
    required this.onCancel,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final _ComposerMode mode;
  final bool isLoggedIn;
  final bool sending;
  final VoidCallback onSubmit;
  final VoidCallback onCancel;

  /// backend `CommentContent.LENGTH_LIMIT`.
  static const maxLength = 500;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final banner = switch (mode) {
      _NewComment() => null,
      _NewReply(:final nickname) => l10n.comment_replyTo(nickname),
      _EditComment() || _EditReply() => l10n.comment_editing,
    };
    // web CommentForm: 흰 바탕 padding 10 안에 bggray pill (padding 10 12, radius 50,
    // 답글·수정 중이거나 여러 줄이면 radius 10). 입력 16, 비행기는 글자가 있을 때만 보인다.
    return Material(
      color: AppColors.white,
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: ListenableBuilder(
            listenable: controller,
            builder: (context, _) {
              final hasText = controller.text.trim().isNotEmpty;
              final active = banner != null || controller.text.contains('\n');
              return Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: AppColors.bggray,
                  borderRadius: BorderRadius.circular(active ? 10 : 50),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (banner != null) ...[
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              banner,
                              key: const Key('comments.composerBanner'),
                              style: context.typo.labelSmall.copyWith(
                                color: AppColors.gray,
                              ),
                            ),
                          ),
                          IconButton(
                            key: const Key('comments.cancelMode'),
                            tooltip: l10n.comment_cancelButtonAlt,
                            visualDensity: VisualDensity.compact,
                            onPressed: onCancel,
                            icon: SvgPicture.asset(
                              'assets/icons/cancel_button.svg',
                              width: 18,
                              height: 18,
                              colorFilter: const ColorFilter.mode(
                                AppColors.lightgray,
                                BlendMode.srcIn,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            key: const Key('comments.input'),
                            controller: controller,
                            focusNode: focusNode,
                            readOnly: !isLoggedIn,
                            onTap: isLoggedIn
                                ? null
                                : () => requireLogin(context),
                            minLines: 1,
                            maxLines: 3,
                            maxLength: maxLength,
                            textInputAction: TextInputAction.newline,
                            style: context.typo.body.copyWith(
                              fontSize: 16,
                              color: AppColors.black,
                            ),
                            decoration: InputDecoration(
                              counterText: '',
                              isDense: true,
                              contentPadding: EdgeInsets.zero,
                              border: InputBorder.none,
                              hintText: isLoggedIn
                                  ? l10n.comment_placeholder
                                  : l10n.comment_placeholderLogin,
                              hintStyle: context.typo.body.copyWith(
                                fontSize: 16,
                                color: AppColors.lightgray,
                              ),
                            ),
                          ),
                        ),
                        if (hasText)
                          IconButton(
                            key: const Key('comments.send'),
                            tooltip: l10n.comment_send,
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(
                              width: 32,
                              height: 24,
                            ),
                            onPressed: sending ? null : onSubmit,
                            icon: SvgPicture.asset(
                              'assets/icons/airplane_send.svg',
                              width: 20,
                              height: 20,
                              colorFilter: const ColorFilter.mode(
                                AppColors.blue,
                                BlendMode.srcIn,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

const _skeleton = CommentType(
  id: 0,
  userId: 0,
  userNickname: 'nickname',
  userProfileImageUrl: null,
  content: 'skeleton comment content',
  createdDate: '2024-01-01T00:00:00',
  updatedDate: '2024-01-01T00:00:00',
  isDeleted: false,
  replies: [],
  mentions: [],
);

/// web `Comment.tsx` + `Replies.tsx`. 답글은 "N개의 답글 더보기" 를 눌러야 펼친다.
class CommentTile extends StatefulWidget {
  const CommentTile({
    super.key,
    required this.comment,
    this.actions,
    this.initiallyOpened = false,
  });

  final CommentType comment;

  /// null 이면 (skeleton) 버튼을 보이지 않는다.
  final CommentActions? actions;
  final bool initiallyOpened;

  @override
  State<CommentTile> createState() => _CommentTileState();
}

class _CommentTileState extends State<CommentTile> {
  late bool _repliesOpened = widget.initiallyOpened;

  @override
  void didUpdateWidget(CommentTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initiallyOpened) _repliesOpened = true;
  }

  Future<void> _block(int userId, String nickname) async {
    // 차단하면 댓글이 다시 읽혀 이 tile 이 사라질 수 있으므로 콜백을 먼저 잡아 둔다.
    final onBlocked = widget.actions?.onBlocked;
    final blocked = await confirmBlock(
      context,
      userId: userId,
      nickname: nickname,
    );
    if (blocked) onBlocked?.call(userId);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = widget.comment;
    final actions = widget.actions;
    final me = actions?.currentUserId;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _CommentBody(
            keyPrefix: 'comment.${c.id}',
            userId: c.isDeleted ? null : c.userId,
            nickname: c.isDeleted ? l10n.comment_unknown : c.userNickname,
            profileImageUrl: c.isDeleted ? null : c.userProfileImageUrl,
            date: c.updatedDate,
            content: c.isDeleted ? l10n.comment_deletedMessage : c.content,
            isDeleted: c.isDeleted,
            imageSize: 30,
            onReply: actions == null || c.isDeleted
                ? null
                : () => actions.onReply(c, null),
            onEdit: actions != null && !c.isDeleted && c.userId == me
                ? () => actions.onEditComment(c)
                : null,
            onDelete: actions != null && !c.isDeleted && c.userId == me
                ? () => actions.onDeleteComment(c)
                : null,
            // 로그인했고, 남이 쓴 지워지지 않은 댓글만 신고할 수 있다 (web `Comment.tsx`).
            onReport: me != null && !c.isDeleted && c.userId != me
                ? () => showReportSheet(
                    context,
                    targetType: ReportTargetType.comment,
                    targetId: c.id,
                  )
                : null,
            onBlock: me != null && !c.isDeleted && c.userId != me
                ? () => _block(c.userId, c.userNickname)
                : null,
          ),
          if (c.replies.isNotEmpty && !_repliesOpened)
            Padding(
              padding: const EdgeInsets.fromLTRB(40, 8, 0, 0),
              child: GestureDetector(
                key: Key('comment.${c.id}.showReplies'),
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _repliesOpened = true),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(width: 20, height: 1, color: AppColors.lightgray),
                    const SizedBox(width: 6),
                    Text(
                      l10n.comment_moreReply(c.replies.length),
                      style: context.typo.labelSmall.copyWith(
                        color: AppColors.gray,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (_repliesOpened)
            for (final reply in c.replies)
              Padding(
                padding: const EdgeInsets.fromLTRB(40, 12, 0, 0),
                child: _CommentBody(
                  keyPrefix: 'reply.${reply.id}',
                  userId: reply.userId,
                  nickname: reply.userNickname,
                  profileImageUrl: reply.userProfileImageUrl,
                  date: reply.updatedDate,
                  content: reply.content,
                  isDeleted: false,
                  imageSize: 20,
                  onReply: actions == null || c.isDeleted
                      ? null
                      : () => actions.onReply(c, reply),
                  onEdit: actions != null && reply.userId == me
                      ? () => actions.onEditReply(reply)
                      : null,
                  onDelete: actions != null && reply.userId == me
                      ? () => actions.onDeleteReply(reply)
                      : null,
                  onReport: me != null && reply.userId != me
                      ? () => showReportSheet(
                          context,
                          targetType: ReportTargetType.reply,
                          targetId: reply.id,
                        )
                      : null,
                  onBlock: me != null && reply.userId != me
                      ? () => _block(reply.userId, reply.userNickname)
                      : null,
                ),
              ),
        ],
      ),
    );
  }
}

class _CommentBody extends StatelessWidget {
  const _CommentBody({
    required this.keyPrefix,
    required this.userId,
    required this.nickname,
    required this.profileImageUrl,
    required this.date,
    required this.content,
    required this.isDeleted,
    required this.imageSize,
    this.onReply,
    this.onEdit,
    this.onDelete,
    this.onReport,
    this.onBlock,
  });

  final String keyPrefix;

  /// 탈퇴/삭제된 댓글이면 null (프로필로 이동하지 않는다).
  final int? userId;
  final String nickname;
  final String? profileImageUrl;
  final String date;
  final String content;
  final bool isDeleted;
  final double imageSize;
  final VoidCallback? onReply;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final VoidCallback? onReport;
  final VoidCallback? onBlock;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    void openProfile() {
      final id = userId;
      if (id != null) context.push(AppRoutes.myList('$id'));
    }

    // web Comment.css.ts: 작성자 12/600, 시간 10/500 gray2, 본문 12/500 -0.36, 답글·신고 10/500 gray2.
    final smallAction = context.typo.labelSmall.copyWith(
      fontSize: 10,
      letterSpacing: 0,
      fontWeight: FontWeight.w500,
      color: AppColors.gray2,
    );
    final hasActions = onReply != null || onReport != null || onBlock != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GestureDetector(
              onTap: openProfile,
              child: UserProfileImage(
                src: profileImageUrl,
                size: imageSize,
                semanticLabel: l10n.comment_profileImageAlt,
              ),
            ),
            const SizedBox(width: 8.85),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Flexible(
                        child: GestureDetector(
                          onTap: openProfile,
                          child: Text(
                            nickname,
                            overflow: TextOverflow.ellipsis,
                            style: context.typo.label.copyWith(
                              fontSize: 12,
                              letterSpacing: 0,
                              fontWeight: FontWeight.w600,
                              color: AppColors.black,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(timeDiff(date, l10n), style: smallAction),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    content,
                    style: context.typo.label.copyWith(
                      fontSize: 12,
                      letterSpacing: -0.36,
                      fontWeight: isDeleted ? FontWeight.w400 : FontWeight.w500,
                      color: isDeleted ? AppColors.gray2 : AppColors.black,
                    ),
                  ),
                ],
              ),
            ),
            // web actionButtonWrapper: 내 댓글이면 오른쪽 위 20 에 연필·휴지통 17 (lightgray), 사이 8.
            if (onEdit != null || onDelete != null) ...[
              const SizedBox(width: 16),
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 20, 0, 0),
                child: Row(
                  children: [
                    if (onEdit != null)
                      _IconAction(
                        key: Key('$keyPrefix.edit'),
                        asset: 'assets/icons/edit_pen.svg',
                        label: l10n.comment_edit,
                        onTap: onEdit!,
                      ),
                    if (onEdit != null && onDelete != null)
                      const SizedBox(width: 8),
                    if (onDelete != null)
                      _IconAction(
                        key: Key('$keyPrefix.delete'),
                        asset: 'assets/icons/trash_can.svg',
                        label: l10n.common_delete,
                        onTap: onDelete!,
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
        // web commentActions: 아래 6, 답글 버튼은 왼쪽 40 들여서, 버튼 사이 10.
        if (hasActions)
          Padding(
            padding: const EdgeInsets.fromLTRB(40, 6, 0, 0),
            child: Wrap(
              spacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (onReply != null)
                  GestureDetector(
                    key: Key('$keyPrefix.reply'),
                    onTap: onReply,
                    child: Text(l10n.comment_reply, style: smallAction),
                  ),
                if (onReport != null)
                  GestureDetector(
                    key: Key('$keyPrefix.report'),
                    onTap: onReport,
                    child: Text(l10n.report_button, style: smallAction),
                  ),
                if (onBlock != null)
                  GestureDetector(
                    key: Key('$keyPrefix.block'),
                    onTap: onBlock,
                    child: Text(l10n.block_button, style: smallAction),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// 내 댓글의 수정·삭제 아이콘 (web `edit_pen.svg`, `trash_can.svg` 17, lightgray).
class _IconAction extends StatelessWidget {
  const _IconAction({
    super.key,
    required this.asset,
    required this.label,
    required this.onTap,
  });

  final String asset;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: InkResponse(
        onTap: onTap,
        radius: 16,
        child: SvgPicture.asset(
          asset,
          width: 17,
          height: 17,
          colorFilter: const ColorFilter.mode(
            AppColors.lightgray,
            BlendMode.srcIn,
          ),
        ),
      ),
    );
  }
}
