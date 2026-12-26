import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../network/api_exception.dart';

/// Câu thông báo lỗi tiếng Việt để hiển thị cho người dùng, từ bất kỳ lỗi nào
/// (lỗi API, mất mạng, hết thời gian chờ...). Không bao giờ trả về tiền tố
/// "Exception: " hay tên lớp lỗi tiếng Anh.
String errorText(Object e) {
  if (e is ApiException) return e.message;
  if (e is TimeoutException) return ApiMessages.timeout;
  if (e is SocketException || e is http.ClientException || e is HandshakeException) {
    return ApiMessages.network;
  }
  final text = e.toString();
  if (text.startsWith('Exception: ')) return text.substring('Exception: '.length);
  if (e is FormatException || e is TypeError || e is StateError) return ApiMessages.unknown;
  return text;
}
