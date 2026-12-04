import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';

import '../../../core/auth/current_user.dart';
import '../../../core/l10n/gen/app_localizations.dart';
import '../../../core/models/user_profile_type.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/typography.dart';
import '../../../core/upload/image_compressor.dart';
import '../../../core/upload/image_source.dart';
import '../../../core/upload/presigned_uploader.dart';
import '../../../core/validation/validators.dart';
import '../../../core/widgets/app_network_image.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/toast.dart';
import '../../user/application/user_providers.dart';
import '../../user/data/user_api.dart';
import '../../../core/widgets/listy_header.dart';

/// web `/account/profile`.
class ProfileEditScreen extends ConsumerWidget {
  const ProfileEditScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userId = ref.watch(currentUserIdProvider);
    final user = userId == null ? null : ref.watch(userProvider(userId));
    final data = user?.value;
    if (data != null) return ProfileEditForm(user: data);
    return Scaffold(
      appBar: const ListyHeader(),
      body: user != null && user.hasError
          ? ErrorView(
              error: user.error!,
              onRetry: () => ref.invalidate(userProvider(userId!)),
            )
          : const Center(child: CircularProgressIndicator()),
    );
  }
}

/// 프로필/배경 이미지 선택. 기본 이미지 URL 이거나 기기에서 고른 파일이다.
sealed class _ImageChoice {
  const _ImageChoice();
}

class _DefaultImage extends _ImageChoice {
  const _DefaultImage(this.url);

  final String url;
}

class _LocalImage extends _ImageChoice {
  const _LocalImage(this.image);

  final PickedImage image;
}

enum _NicknameStatus { unchanged, checking, available, duplicated, notAllowed }

/// 닉네임 정책/중복 검사 (web `ProfileForm.tsx`: 500ms debounce 후 두 API 를 부른다),
/// 소개, 기본 배경/프로필 이미지 또는 직접 올린 이미지.
class ProfileEditForm extends ConsumerStatefulWidget {
  const ProfileEditForm({super.key, required this.user});

  final UserType user;

  @override
  ConsumerState<ProfileEditForm> createState() => _ProfileEditFormState();
}

class _ProfileEditFormState extends ConsumerState<ProfileEditForm> {
  static const _debounce = Duration(milliseconds: 500);

  late final _nickname = TextEditingController(text: widget.user.nickname);
  late final _description = TextEditingController(
    text: widget.user.description ?? '',
  );
  _ImageChoice? _profile;
  _ImageChoice? _background;
  _NicknameStatus _status = _NicknameStatus.unchanged;
  Timer? _timer;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _description.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _timer?.cancel();
    _nickname.dispose();
    _description.dispose();
    super.dispose();
  }

  bool get _nicknameChanged => _nickname.text != widget.user.nickname;

  bool get _dirty =>
      _nicknameChanged ||
      _description.text != (widget.user.description ?? '') ||
      _profile != null ||
      _background != null;

  void _onNicknameChanged(String value) {
    _timer?.cancel();
    final l10n = AppLocalizations.of(context);
    setState(() {
      _status = _nicknameChanged
          ? _NicknameStatus.checking
          : _NicknameStatus.unchanged;
    });
    if (!_nicknameChanged || validateNickname(l10n, value) != null) return;
    _timer = Timer(_debounce, () => _checkNickname(value));
  }

  Future<void> _checkNickname(String nickname) async {
    final api = ref.read(userApiProvider);
    try {
      final allowed = await api.isNicknameAllowed(nickname);
      final duplicated = allowed && await api.isNicknameDuplicated(nickname);
      if (!mounted || _nickname.text != nickname) return;
      setState(() {
        _status = !allowed
            ? _NicknameStatus.notAllowed
            : duplicated
            ? _NicknameStatus.duplicated
            : _NicknameStatus.available;
      });
    } on Exception {
      if (mounted && _nickname.text == nickname) {
        setState(() => _status = _NicknameStatus.checking);
      }
    }
  }

  Future<_ImageChoice?> _pick() async {
    final l10n = AppLocalizations.of(context);
    final picked = await ref.read(pickImageProvider)();
    if (picked == null || !mounted) return null;
    if (picked.bytes.length > ListRules.maxImageInputBytes) {
      showToast(context, l10n.toast_imageSizeError);
      return null;
    }
    return _LocalImage(picked);
  }

  String? _nicknameError(AppLocalizations l10n) =>
      validateNickname(l10n, _nickname.text) ??
      switch (_status) {
        _NicknameStatus.duplicated => l10n.validation_nicknameDuplicated,
        _NicknameStatus.notAllowed => l10n.validation_nicknameNotAllowed,
        _ => null,
      };

  bool _canSave(AppLocalizations l10n) =>
      _dirty &&
      !_saving &&
      validateNickname(l10n, _nickname.text) == null &&
      validateProfileDescription(l10n, _description.text) == null &&
      (_status == _NicknameStatus.unchanged ||
          _status == _NicknameStatus.available);

  /// web `updateProfile.ts`: `PATCH /users/{id}` → 새 파일이 있으면 `POST /users/upload-url` →
  /// presigned PUT → `POST /users/upload-complete`. 파일을 고른 이미지는 PATCH 에 넣지 않고
  /// 업로드 완료가 채운다 (web 은 빈 문자열을 보내 업로드가 실패하면 이미지가 비었다).
  Future<void> _save() async {
    final l10n = AppLocalizations.of(context);
    final router = GoRouter.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = true);
    final user = widget.user;
    try {
      final compressor = ref.read(imageCompressorProvider);
      Future<({Uint8List bytes, String mimeType})?> prepare(
        _ImageChoice? choice,
      ) async => choice is _LocalImage
          ? compressor.prepareForUpload(
              choice.image.bytes,
              mimeType: choice.image.mimeType,
            )
          : null;
      final profileFile = await prepare(_profile);
      final backgroundFile = await prepare(_background);

      String? urlOf(_ImageChoice? choice, String? current) => switch (choice) {
        _DefaultImage(:final url) => url,
        _LocalImage() => null,
        null => current,
      };
      final api = ref.read(userApiProvider);
      await api.updateProfile(
        user.id,
        nickname: _nickname.text,
        description: _description.text,
        profileImageUrl: urlOf(_profile, user.profileImageUrl),
        backgroundImageUrl: urlOf(_background, user.backgroundImageUrl),
      );

      if (profileFile != null || backgroundFile != null) {
        final profileExtension = profileFile == null
            ? null
            : uploadExtensionOf(profileFile.mimeType);
        final backgroundExtension = backgroundFile == null
            ? null
            : uploadExtensionOf(backgroundFile.mimeType);
        final urls = await api.createImageUploadUrls(
          profileExtension: profileExtension,
          backgroundExtension: backgroundExtension,
        );
        final uploader = ref.read(presignedUploaderProvider);
        if (profileFile != null) {
          await uploader.put(
            urls.profile,
            profileFile.bytes,
            contentType: profileFile.mimeType,
          );
        }
        if (backgroundFile != null) {
          await uploader.put(
            urls.background,
            backgroundFile.bytes,
            contentType: backgroundFile.mimeType,
          );
        }
        await api.completeImageUpload(
          profileExtension: profileExtension,
          backgroundExtension: backgroundExtension,
        );
      }
      ref.invalidate(userProvider(user.id));
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.toast_updateProfileSuccess)),
      );
      if (router.canPop()) router.pop();
    } on Exception {
      if (!mounted) return;
      setState(() => _saving = false);
      showToast(context, l10n.toast_updateProfileError);
    }
  }

  Widget _imageOf(_ImageChoice? choice, String? current, {double? size}) =>
      switch (choice) {
        _LocalImage(:final image) => Image.memory(
          image.bytes,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => const ColoredBox(color: AppColors.bggray),
        ),
        _DefaultImage(:final url) => AppNetworkImage(
          url: url,
          width: size,
          height: size,
        ),
        null => AppNetworkImage(url: current, width: size, height: size),
      };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final nicknameError = _nicknameChanged ? _nicknameError(l10n) : null;
    final descriptionError = validateProfileDescription(
      l10n,
      _description.text,
    );
    final profiles = ref.watch(defaultProfileImagesProvider).value ?? const [];
    final backgrounds =
        ref.watch(defaultBackgroundImagesProvider).value ?? const [];
    final inputText = context.typo.bodyRegular.copyWith(
      color: AppColors.bluegray10,
    );
    // web ProfileForm.css.ts inputText/textarea: 테두리 없이 박스([_InputBox]) 안에 둔다.
    InputDecoration plain(String hint) => InputDecoration(
      hintText: hint,
      hintStyle: context.typo.bodyRegular.copyWith(color: AppColors.bluegray6),
      isCollapsed: true,
      border: InputBorder.none,
    );
    return Scaffold(
      appBar: ListyHeader(
        title: l10n.account_profileSetting,
        actions: [
          // web `BlueButton`: BodyRegular, padding 2 12, radius 16, blue / 비활성 lightgray, 흰 글자.
          Center(
            child: TextButton(
              key: const Key('profile.save'),
              onPressed: _canSave(l10n) ? _save : null,
              style: TextButton.styleFrom(
                backgroundColor: AppColors.blue,
                foregroundColor: AppColors.white,
                disabledBackgroundColor: AppColors.lightgray,
                disabledForegroundColor: AppColors.white,
                textStyle: context.typo.bodyRegular,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 2,
                ),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: const StadiumBorder(),
              ),
              child: Text(l10n.account_save),
            ),
          ),
          const SizedBox(width: 12),
        ],
      ),
      // web page.css.ts content: padding 18 16, 미리보기와 form 사이 gap 24. form 은 maxWidth 400.
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 40),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _preview(),
                  const SizedBox(height: 24),
                  _Field(
                    label: l10n.account_nickname,
                    message: nicknameError != null
                        ? _Message(nicknameError, success: false)
                        : _status == _NicknameStatus.available
                        ? _Message(
                            l10n.account_nicknameAvailable,
                            success: true,
                          )
                        : null,
                    children: [
                      TextField(
                        key: const Key('profile.nickname'),
                        controller: _nickname,
                        style: inputText,
                        // 11자째를 받아 최대 길이 오류를 보여 준다 (web 은 maxLength 10 으로 막는다).
                        inputFormatters: [
                          LengthLimitingTextInputFormatter(
                            ProfileRules.nicknameMax + 1,
                          ),
                        ],
                        onChanged: _onNicknameChanged,
                        decoration: plain(
                          l10n.profile_nicknameHint(ProfileRules.nicknameMax),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 32),
                  _Field(
                    key: const Key('profile.description.box'),
                    label: l10n.account_introduce,
                    message: descriptionError == null
                        ? null
                        : _Message(descriptionError, success: false),
                    children: [
                      TextField(
                        key: const Key('profile.description'),
                        controller: _description,
                        style: inputText,
                        minLines: 2,
                        maxLines: 4,
                        inputFormatters: [
                          LengthLimitingTextInputFormatter(
                            ProfileRules.descriptionMax + 1,
                          ),
                        ],
                        decoration: plain(l10n.profile_descriptionHint),
                      ),
                      // web textLength: 박스 안 오른쪽 아래.
                      Text(
                        l10n.common_lengthCounter(
                          _description.text.length,
                          ProfileRules.descriptionMax,
                        ),
                        key: const Key('profile.description.counter'),
                        textAlign: TextAlign.end,
                        style: context.typo.bodyRegular.copyWith(
                          color: AppColors.bluegray6,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 32),
                  _Field(
                    label: l10n.account_backgroundImage,
                    children: [
                      _ImageOptions(
                        keyPrefix: 'profile.background',
                        images: backgrounds,
                        selectedUrl: switch (_background) {
                          _DefaultImage(:final url) => url,
                          _LocalImage() => null,
                          null => widget.user.backgroundImageUrl,
                        },
                        hasLocal: _background is _LocalImage,
                        circle: false,
                        onDefault: (url) =>
                            setState(() => _background = _DefaultImage(url)),
                        onUpload: () async {
                          final choice = await _pick();
                          if (choice != null) {
                            setState(() => _background = choice);
                          }
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 32),
                  _Field(
                    label: l10n.profile_profileImage,
                    children: [
                      _ImageOptions(
                        keyPrefix: 'profile.profile',
                        images: profiles,
                        selectedUrl: switch (_profile) {
                          _DefaultImage(:final url) => url,
                          _LocalImage() => null,
                          null => widget.user.profileImageUrl,
                        },
                        hasLocal: _profile is _LocalImage,
                        circle: true,
                        onDefault: (url) =>
                            setState(() => _profile = _DefaultImage(url)),
                        onUpload: () async {
                          final choice = await _pick();
                          if (choice != null) setState(() => _profile = choice);
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// web `ImagePreview.css.ts`: 높이 230, radius 30 카드. 프로필은 왼쪽 23 에서 세로 가운데,
  /// 90×90 원, 흰 3px 테두리.
  Widget _preview() => ClipRRect(
    key: const Key('profile.preview'),
    borderRadius: BorderRadius.circular(30),
    child: SizedBox(
      height: 230,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _imageOf(_background, widget.user.backgroundImageUrl),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 23),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Container(
                width: 90,
                height: 90,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: AppColors.white,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.white, width: 3),
                ),
                child: ClipOval(
                  child: _imageOf(
                    _profile,
                    widget.user.profileImageUrl,
                    size: 84,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// web `ProfileForm.css.ts` validationMessage 의 내용.
class _Message {
  const _Message(this.text, {required this.success});

  final String text;
  final bool success;
}

/// web `ProfileForm.css.ts` field: `BodyBold` label (아래 12), 흰 inputContainer
/// (padding 12 14, radius 12, gap 8), 그 아래 오류/성공 메시지 (위 6, 왼쪽 6, gap 4.5).
class _Field extends StatelessWidget {
  const _Field({
    super.key,
    required this.label,
    required this.children,
    this.message,
  });

  final String label;
  final List<Widget> children;
  final _Message? message;

  @override
  Widget build(BuildContext context) {
    final message = this.message;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: context.typo.bodyBold),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: AppColors.white,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: children,
          ),
        ),
        if (message != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 6, 0, 0),
            child: Row(
              spacing: 4.5,
              children: [
                SvgPicture.asset(
                  message.success
                      ? 'assets/icons/check_blue.svg'
                      : 'assets/icons/error_x.svg',
                ),
                Flexible(
                  child: Text(
                    message.text,
                    style: context.typo.label.copyWith(
                      color: message.success ? AppColors.blue : AppColors.red,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// 직접 올리기(카메라) + 기본 이미지 목록. web `ProfileForm.css.ts`:
/// 배경은 4열 grid (열 gap 8, 행 gap 10), 칸은 maxWidth 85 · 높이 47 · radius 15.
/// 프로필은 가로 한 줄 (gap 14, space-between), 원 지름 30~50.
/// 바탕 `bggray`, 흰 2px 테두리, 고르면 파란 2px.
class _ImageOptions extends StatelessWidget {
  const _ImageOptions({
    required this.keyPrefix,
    required this.images,
    required this.selectedUrl,
    required this.hasLocal,
    required this.circle,
    required this.onDefault,
    required this.onUpload,
  });

  static const _columns = 4;
  static const _columnGap = 8.0;
  static const _rowGap = 10.0;
  static const _backgroundMaxWidth = 85.0;
  static const _backgroundHeight = 47.0;
  static const _profileGap = 14.0;
  static const _profileMin = 30.0;
  static const _profileMax = 50.0;

  final String keyPrefix;
  final List<DefaultImageType> images;
  final String? selectedUrl;
  final bool hasLocal;
  final bool circle;
  final ValueChanged<String> onDefault;
  final VoidCallback onUpload;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final count = images.length + 1;
        final double optionWidth;
        final double optionHeight;
        if (circle) {
          optionWidth = ((width - _profileGap * (count - 1)) / count).clamp(
            _profileMin,
            _profileMax,
          );
          optionHeight = optionWidth;
        } else {
          final cell = (width - _columnGap * (_columns - 1)) / _columns;
          optionWidth = cell < _backgroundMaxWidth ? cell : _backgroundMaxWidth;
          optionHeight = _backgroundHeight;
        }

        Widget option({
          required Key key,
          required bool selected,
          required VoidCallback onTap,
          required Widget child,
        }) {
          final radius = circle ? null : BorderRadius.circular(15);
          final shape = circle ? BoxShape.circle : BoxShape.rectangle;
          return GestureDetector(
            key: key,
            onTap: onTap,
            child: Container(
              width: optionWidth,
              height: optionHeight,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: AppColors.bggray,
                shape: shape,
                borderRadius: radius,
              ),
              foregroundDecoration: BoxDecoration(
                shape: shape,
                borderRadius: radius,
                border: Border.all(
                  color: selected ? AppColors.blue : AppColors.white,
                  width: 2,
                ),
              ),
              child: child,
            ),
          );
        }

        final children = [
          Semantics(
            button: true,
            label: l10n.profile_uploadImage,
            child: option(
              key: Key('$keyPrefix.upload'),
              selected: hasLocal,
              onTap: onUpload,
              child: Center(child: SvgPicture.asset('assets/icons/camera.svg')),
            ),
          ),
          for (final (index, image) in images.indexed)
            Semantics(
              button: true,
              selected: !hasLocal && selectedUrl == image.imageUrl,
              label: l10n.profile_defaultImage(index + 1),
              child: option(
                key: Key('$keyPrefix.${image.name}'),
                selected: !hasLocal && selectedUrl == image.imageUrl,
                onTap: () => onDefault(image.imageUrl),
                child: AppNetworkImage(
                  url: image.imageUrl,
                  width: optionWidth,
                  height: optionHeight,
                  memCacheWidth: optionWidth,
                ),
              ),
            ),
        ];

        if (!circle) {
          final cell = (width - _columnGap * (_columns - 1)) / _columns;
          return Column(
            spacing: _rowGap,
            children: [
              for (var i = 0; i < children.length; i += _columns)
                Row(
                  spacing: _columnGap,
                  children: [
                    for (final child in children.skip(i).take(_columns))
                      SizedBox(
                        width: cell,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: child,
                        ),
                      ),
                  ],
                ),
            ],
          );
        }
        final fits = optionWidth * count + _profileGap * (count - 1) <= width;
        return fits
            ? Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: children,
              )
            : SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(spacing: _profileGap, children: children),
              );
      },
    );
  }
}
