import 'dart:async';

import 'package:room_rental_mobile/core/offline/local_cipher.dart';

/// Kiểm thử không có Keystore của máy: giữ khóa mã hóa trong bộ nhớ.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  LocalCipher.shared = LocalCipher(MemoryKeyStore());
  await testMain();
}
