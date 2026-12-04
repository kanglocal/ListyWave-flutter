import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../core/l10n/gen/app_localizations.dart';
import '../../../core/models/list_type.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/typography.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_network_image.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/infinite_scroll.dart';
import '../../../core/widgets/no_data.dart';
import '../application/collection_providers.dart';
import 'widgets/folder_actions.dart';
import '../../../core/widgets/listy_header.dart';

enum _FolderMenu { rename, delete }

/// web `/collection/[folderId]`: 폴더 안 콜렉트 리스트 (infinite grid), 이름 바꾸기/삭제.
/// folderId 0 은 모든 폴더를 합친 "전체" 라 메뉴가 없다.
class CollectionFolderScreen extends ConsumerWidget {
  const CollectionFolderScreen({super.key, required this.folderId});

  final String folderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final id = int.tryParse(folderId);
    if (id == null) {
      return Scaffold(
        appBar: const ListyHeader(),
        body: NoDataView(message: l10n.collection_noCollection),
      );
    }
    final isEntire = id == entireFolderId;
    final folders = ref.watch(foldersProvider).value;
    final folderName = isEntire
        ? l10n.collection_entire
        : folders?.where((f) => f.folderId == id).firstOrNull?.folderName ?? '';
    final collection = ref.watch(collectionProvider(id));
    final page = collection.value;

    Future<void> onMenu(_FolderMenu menu) async {
      switch (menu) {
        case _FolderMenu.rename:
          await renameFolder(
            context,
            ref,
            folderId: id,
            currentName: folderName,
          );
        case _FolderMenu.delete:
          final router = GoRouter.of(context);
          if (await deleteFolder(context, ref, folderId: id)) {
            router.canPop() ? router.pop() : router.go(AppRoutes.collection);
          }
      }
    }

    final Widget body;
    if (page == null && collection.hasError) {
      body = ErrorView(
        error: collection.error!,
        onRetry: () => ref.invalidate(collectionProvider(id)),
      );
    } else if (page == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (page.items.isEmpty) {
      body = NoDataView(
        message: l10n.collection_noCollection,
        buttonLabel: l10n.common_back,
        onButtonPressed: () =>
            context.canPop() ? context.pop() : context.go(AppRoutes.collection),
      );
    } else {
      body = InfiniteScroll(
        canLoadMore: page.hasNext && !page.isLoadingMore,
        onLoadMore: () => ref.read(collectionProvider(id).notifier).loadMore(),
        child: RefreshIndicator(
          onRefresh: () => ref.read(collectionProvider(id).notifier).refresh(),
          // web Collections.css.ts container: 2열, 사이 12, padding 24 16.
          child: GridView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 40),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
            ),
            itemCount: page.items.length,
            itemBuilder: (context, index) =>
                _CollectedListCard(list: page.items[index].list),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: ListyHeader(
        title: folderName,
        actions: [
          if (!isEntire)
            PopupMenuButton<_FolderMenu>(
              key: const Key('collection.detailMenu'),
              tooltip: l10n.collection_folderMenu,
              onSelected: onMenu,
              itemBuilder: (_) => [
                PopupMenuItem(
                  key: const Key('collection.menu.rename'),
                  value: _FolderMenu.rename,
                  child: Text(l10n.collection_renameFolder),
                ),
                PopupMenuItem(
                  key: const Key('collection.menu.delete'),
                  value: _FolderMenu.delete,
                  child: Text(l10n.collection_deleteFolder),
                ),
              ],
            ),
        ],
      ),
      body: body,
    );
  }
}

/// web `ShapeSimpleList`: 정사각형 흰 카드 (radius 20). 대표 이미지가 있으면 원 안에
/// 이미지를 깔고 20% 어둡게 덮은 뒤 글자를 흰색으로 쓴다.
class _CollectedListCard extends StatelessWidget {
  const _CollectedListCard({required this.list});

  final CollectionListType list;

  @override
  Widget build(BuildContext context) {
    final image = list.representativeImageUrl;
    final hasImage = image != null && image.isNotEmpty;
    final textColor = hasImage ? AppColors.white : AppColors.black;
    final content = Stack(
      fit: StackFit.expand,
      children: [
        if (hasImage) ...[
          // 2열 grid 썸네일이라 화면 폭의 절반 정도만 decode 한다.
          AppNetworkImage(url: image, memCacheWidth: 200),
          const ColoredBox(color: Color(0x33000000)),
        ] else
          const ColoredBox(color: AppColors.white),
        Padding(
          padding: const EdgeInsets.all(10),
          // 크기가 고정이라 글자가 커지면 (접근성 글자 크기) 넘치는 대신 내용 전체를 줄인다.
          child: LayoutBuilder(
            builder: (context, constraints) => FittedBox(
              fit: BoxFit.scaleDown,
              child: SizedBox(
                width: constraints.maxWidth,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // category: LabelSmall, blue 바탕 흰 글자, padding 2 6, radius 20.
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.blue,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        list.category,
                        style: context.typo.labelSmall.copyWith(
                          color: AppColors.white,
                        ),
                      ),
                    ),
                    // info: 폭 70%, 위 6 아래 5, 사이 4. title Label 600, owner LabelSmall 400.
                    FractionallySizedBox(
                      widthFactor: 0.7,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(0, 6, 0, 5),
                        child: Column(
                          children: [
                            Text(
                              list.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: context.typo.label.copyWith(
                                fontWeight: FontWeight.w600,
                                color: textColor,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              list.ownerNickname,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.typo.labelSmall.copyWith(
                                fontWeight: FontWeight.w400,
                                color: textColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    for (final (index, item) in list.listItems.indexed) ...[
                      if (index > 0) const SizedBox(height: 5),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6.2,
                          vertical: 4.5,
                        ),
                        decoration: BoxDecoration(
                          color: hasImage
                              ? const Color(0x4DF5FAFF)
                              : const Color(0xFFF5FAFF),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Text(
                          '${item.rank}. ${item.title}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.typo.label.copyWith(
                            fontSize: 10,
                            letterSpacing: 0,
                            color: hasImage ? AppColors.white : AppColors.blue,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Text(
                      formatDate(list.updatedDate),
                      style: context.typo.label.copyWith(
                        fontSize: 9,
                        letterSpacing: 0,
                        color: textColor,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
    return GestureDetector(
      key: Key('collection.list.${list.id}'),
      onTap: () => context.push(AppRoutes.listDetail('${list.id}')),
      child: hasImage
          ? ClipOval(child: content)
          : ClipRRect(borderRadius: BorderRadius.circular(20), child: content),
    );
  }
}
