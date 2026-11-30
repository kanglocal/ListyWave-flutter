import 'package:flutter/material.dart';

/// web `toasting({type, txt})` 대신 쓰는 SnackBar (PLAN §6 react-toastify).
///
/// SnackBar 는 web toast 와 달리 쌓이지 않고 하나만 보인다. 그래서 이용 정지 안내
/// ([showSuspendedNotice]) 가 떠 있는 [suspendedNoticeHold] 동안에는 화면별 실패 안내
/// ('댓글 처리에 실패했어요' 등) 로 덮지 않는다. 같은 요청이 실패한 이유가 정지 안내다.
void showToast(BuildContext context, String message) =>
    showToastOn(ScaffoldMessenger.maybeOf(context), message);

/// [showToast] 와 같지만 띄울 messenger 를 직접 받는다. 다른 route 의 sheet 가
/// 자기를 연 화면 (예: 댓글 sheet) 위에 안내를 띄울 때 쓴다.
void showToastOn(ScaffoldMessengerState? messenger, String message) {
  final shownAt = _suspendedNoticeShownAt;
  if (shownAt != null &&
      _toastClock().difference(shownAt) < suspendedNoticeHold) {
    return;
  }
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// bottom sheet 안의 안내 (SnackBar) 가 sheet 에 가려지지 않게, sheet 내용을 자기 messenger 로 감싼다.
/// web toast 는 언제나 맨 위에 뜬다.
class SheetToastHost extends StatelessWidget {
  const SheetToastHost({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ScaffoldMessenger(
    child: Scaffold(
      backgroundColor: Colors.transparent,
      // 키보드 높이는 sheet 쪽 padding 이 이미 처리한다.
      resizeToAvoidBottomInset: false,
      body: child,
    ),
  );
}

/// 이용 정지 안내를 다른 안내가 덮지 못하는 시간. web 의 중복 안내 방지 3초와 같다.
const suspendedNoticeHold = Duration(seconds: 3);

DateTime? _suspendedNoticeShownAt;
DateTime Function() _toastClock = DateTime.now;

/// 이용 정지 안내를 띄운다 (앱 루트 listener 가 부른다).
void showSuspendedNotice(ScaffoldMessengerState messenger, String message) {
  _suspendedNoticeShownAt = _toastClock();
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// 테스트용: 시계를 바꾸고, 정지 안내 기록을 지운다.
@visibleForTesting
void debugResetToast({DateTime Function()? clock}) {
  _toastClock = clock ?? DateTime.now;
  _suspendedNoticeShownAt = null;
}
