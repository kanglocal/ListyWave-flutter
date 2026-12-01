import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/user_profile_type.dart';
import '../../../core/network/dio_provider.dart';
import '../../../core/network/json.dart';

/// backend `BlockController`. web 에는 없는 앱 기능이다 (Apple 1.2, Play UGC 정책).
class BlockApi {
  const BlockApi(this._dio);

  final Dio _dio;

  /// 내가 차단한 회원, 최근에 차단한 순서.
  Future<List<UserProfileType>> getBlockedUsers() async {
    final response = await _dio.get<Object?>('/blocks');
    return asJsonList(response.data, UserProfileType.fromJson);
  }

  /// 204. 이미 차단했어도 성공한다. 서로의 팔로우도 끊긴다.
  Future<void> block(int userId) => _dio.post<void>('/blocks/$userId');

  /// 204. 차단하지 않았어도 성공한다.
  Future<void> unblock(int userId) => _dio.delete<void>('/blocks/$userId');
}

final blockApiProvider = Provider<BlockApi>(
  (ref) => BlockApi(ref.watch(dioProvider)),
);
