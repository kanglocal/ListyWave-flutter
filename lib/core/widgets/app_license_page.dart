import 'package:flutter/material.dart';

/// 오픈소스 라이선스 화면 (앱 전용, web 에 없음). 설정과 인트로 Footer 가 연다.
/// 패키지 라이선스와 `registerFontLicenses` 로 등록한 Pretendard OFL 이 나온다.
void showAppLicensePage(BuildContext context) => showLicensePage(
  context: context,
  applicationName: 'ListyWave',
  useRootNavigator: true,
);
