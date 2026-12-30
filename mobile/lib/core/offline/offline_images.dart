import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:http/http.dart' as http;

import '../network/api_client.dart';
import 'offline_cache.dart';

/// Ảnh trên mạng (đồng hồ, sự cố, tệp hợp đồng) có bản lưu để xem lại khi mất mạng.
/// Bản lưu mã hóa và bị xóa khi đăng xuất như mọi dữ liệu offline khác.
/// KHÔNG dùng cho ảnh CCCD: ảnh đó cố ý không lưu trên máy.
class OfflineImages {
  OfflineImages._();

  static const _maxBytes = 4 * 1024 * 1024;
  static const _timeout = Duration(seconds: 30);

  static ImageProvider provider(String url) => kIsWeb ? NetworkImage(url) as ImageProvider : _OfflineNetworkImage(url);

  static String? _key(String url) {
    final user = ApiClient.userId;
    if (user == null || user.isEmpty || !url.startsWith('http')) return null;
    return '$user|img|$url';
  }

  /// Ảnh không đổi theo địa chỉ nên có bản lưu thì dùng luôn, không hỏi mạng.
  static Future<Uint8List> load(String url) async {
    final key = _key(url);
    final session = ApiClient.session;
    if (key != null && OfflineCache.has(key)) {
      final copy = await OfflineCache.readBytes(key);
      if (copy != null) return copy;
    }
    final res = await http.get(Uri.parse(url)).timeout(_timeout);
    if (res.statusCode != 200 || res.bodyBytes.isEmpty) {
      throw NetworkImageLoadException(statusCode: res.statusCode, uri: Uri.parse(url));
    }
    final bytes = res.bodyBytes;
    if (key != null && bytes.length <= _maxBytes && ApiClient.session == session && ApiClient.accessToken != null) {
      await OfflineCache.writeBytes(key, bytes);
    }
    return bytes;
  }

  /// Tải sẵn một ảnh nếu chưa có bản lưu.
  static Future<void> prefetch(String url) async {
    final key = _key(url);
    if (key == null || OfflineCache.has(key)) return;
    await load(url);
  }
}

@immutable
class _OfflineNetworkImage extends ImageProvider<_OfflineNetworkImage> {
  final String url;
  const _OfflineNetworkImage(this.url);

  @override
  Future<_OfflineNetworkImage> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_OfflineNetworkImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _load(decode), scale: 1, debugLabel: url);

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    try {
      return await decode(await ui.ImmutableBuffer.fromUint8List(await OfflineImages.load(url)));
    } catch (_) {
      // Bỏ khỏi bộ nhớ đệm để có mạng lại thì thử tải lại.
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(this));
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) => other is _OfflineNetworkImage && other.url == url;

  @override
  int get hashCode => url.hashCode;
}
