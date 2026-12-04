import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../core/auth/auth_controller.dart';
import '../../../core/l10n/gen/app_localizations.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/typography.dart';
import '../../../core/widgets/confirm_dialog.dart';
import '../../../core/widgets/toast.dart';
import '../../../core/widgets/listy_header.dart';

/// web `/account/withdraw`: 안내, 동의 체크, 확인 modal 뒤 `DELETE /withdraw`.
class WithdrawScreen extends ConsumerStatefulWidget {
  const WithdrawScreen({super.key});

  @override
  ConsumerState<WithdrawScreen> createState() => _WithdrawScreenState();
}

class _WithdrawScreenState extends ConsumerState<WithdrawScreen> {
  bool _agreed = false;
  bool _withdrawing = false;

  Future<void> _withdraw() async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showConfirmDialog(
      context,
      message: l10n.account_withdrawModalMessage,
    );
    if (!confirmed || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    setState(() => _withdrawing = true);
    try {
      // 성공하면 로그아웃 상태가 되고 router 가 홈으로 보낸다 (authRedirect).
      await ref.read(authControllerProvider.notifier).withdraw();
      messenger.showSnackBar(SnackBar(content: Text(l10n.toast_withdraw)));
      router.go(AppRoutes.home);
    } on Exception {
      if (!mounted) return;
      setState(() => _withdrawing = false);
      showToast(context, l10n.toast_withdrawError);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final notes = [
      l10n.account_withdrawCheck3,
      l10n.account_withdrawCheck4,
      l10n.account_withdrawCheck5,
    ];
    final enabled = _agreed && !_withdrawing;
    return Scaffold(
      appBar: ListyHeader(title: l10n.account_withdrawal),
      body: SafeArea(
        child: ListView(
          // web page.css.ts main: padding 30 0.
          padding: const EdgeInsets.fromLTRB(0, 30, 0, 30),
          children: [
            // WithdrawalNotice: 가운데 정렬, 사이 18. 로고 원 60, title Header, warning Subtitle red.
            Center(
              child: Container(
                width: 60,
                height: 60,
                decoration: const BoxDecoration(
                  color: AppColors.white,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Image.asset(
                  'assets/icons/logo_circle_wave.png',
                  width: 40,
                  height: 40,
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              l10n.account_withdrawCheck1,
              textAlign: TextAlign.center,
              style: context.typo.header,
            ),
            const SizedBox(height: 18),
            Text(
              l10n.account_withdrawCheck2,
              textAlign: TextAlign.center,
              style: context.typo.subtitle.copyWith(color: AppColors.red),
            ),
            // detailBox: margin 20 30 30 (위는 gap 18 에 더해진다), padding 18 16, Label 150%,
            // bluegray10, 흰 바탕 radius 20. 줄 사이 gap 8.
            Container(
              margin: const EdgeInsets.fromLTRB(30, 38, 30, 30),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
              decoration: BoxDecoration(
                color: AppColors.white,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final note in notes)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('•', style: _noteStyle(context)),
                        const SizedBox(width: 8),
                        Expanded(child: Text(note, style: _noteStyle(context))),
                      ],
                    ),
                ],
              ),
            ),
            // AgreementConfirmation: 동의 줄 (padding 0 10 22, 아래 1px bluegray8) 과 버튼 사이 42.
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: AppColors.bluegray8),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 22),
                  child: InkWell(
                    key: const Key('withdraw.agree'),
                    onTap: () => setState(() => _agreed = !_agreed),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 24,
                          height: 24,
                          child: Checkbox(
                            value: _agreed,
                            activeColor: const Color(0xFF3D95FF),
                            side: const BorderSide(
                              color: AppColors.bluegray8,
                              width: 1.5,
                            ),
                            onChanged: (value) =>
                                setState(() => _agreed = value ?? false),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            l10n.account_withdrawMessage,
                            style: context.typo.label.copyWith(
                              color: AppColors.bluegray10,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 42),
            // web 이 실제로 쓰는 AgreementConfirmation.css confirmButton: Body, padding 8 32,
            // radius 50. 활성 blue/white, 비활성 white 바탕 bluegray8 글자.
            Center(
              child: FilledButton(
                key: const Key('withdraw.submit'),
                onPressed: enabled ? _withdraw : null,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.blue,
                  foregroundColor: AppColors.white,
                  disabledBackgroundColor: AppColors.white,
                  disabledForegroundColor: AppColors.bluegray8,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 32,
                    vertical: 8,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: const StadiumBorder(),
                  textStyle: context.typo.body,
                ),
                child: Text(l10n.account_withdraw),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

TextStyle _noteStyle(BuildContext context) =>
    context.typo.label.copyWith(height: 1.5, color: AppColors.bluegray10);
