import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

import '../network/api_client.dart';
import '../services/maintenance_service.dart';
import '../services/meter_reading_service.dart';
import 'gate_scans.dart';
import 'offline_cache.dart';
import 'outbox.dart';

/// Các việc ghi dùng được khi mất mạng. Trả về null nghĩa là "đã lưu trên máy, sẽ gửi sau".
class OfflineWrites {
  OfflineWrites._();

  static const meterKind = 'meter';
  static const ticketKind = 'ticket';
  static const completeKind = 'complete';

  /// Gửi ngầm thì chờ lâu hơn: không có ai ngồi đợi, mạng yếu vẫn gửi được ảnh.
  static const queueTimeout = Duration(seconds: 90);

  static String meterKey(int roomId, int serviceId, String billingMonth) =>
      'meter|$roomId|$serviceId|$billingMonth';

  static String completeKey(int ticketId) => 'complete|$ticketId';

  /// Giờ trên máy lúc người dùng làm việc đó, gửi kèm để máy chủ ghi đúng thời điểm.
  static String _deviceTime(DateTime t) => t.toUtc().toIso8601String();

  static void registerSenders() {
    Outbox.senders[meterKind] = _sendMeter;
    Outbox.senders[ticketKind] = _sendTicket;
    Outbox.senders[completeKind] = _sendComplete;
    Outbox.senders[GateScans.kind] = _sendGate;
  }

  /// Banner đang báo offline thì lưu ngay, khỏi bắt người dùng chờ hết giờ.
  static bool get _knownOffline =>
      OfflineStatus.savedAt.value != null && Outbox.isReady && ApiClient.userId != null;

  static Future<MeterReading?> submitMeter({
    required int roomId,
    required String roomLabel,
    required int serviceId,
    required String serviceName,
    String? unit,
    required String billingMonth,
    required double newReading,
    String? base64Image,
    String? mimeType,
  }) async {
    registerSenders();
    final key = meterKey(roomId, serviceId, billingMonth);
    final performedAt = _deviceTime(DateTime.now());

    Future<void> save() {
      final value = [MeterRules.formatReading(newReading), if (unit != null && unit.isNotEmpty) unit].join(' ');
      return Outbox.enqueue(
        kind: meterKind,
        dedupeKey: key,
        title: '$serviceName phòng $roomLabel, ${MeterRules.monthLabel(billingMonth).toLowerCase()}: $value',
        payload: {
          'roomId': roomId,
          'serviceId': serviceId,
          'billingMonth': billingMonth,
          'newReading': newReading,
          'mimeType': mimeType,
          'performedAt': performedAt,
        },
        files: [if (base64Image != null) OutboxFile(name: 'dong_ho', bytes: base64Decode(base64Image))],
      );
    }

    if (_knownOffline) {
      await _saveOrFail(save);
      return null;
    }
    final session = ApiClient.session;
    return Outbox.runForKey(key, () async {
      try {
        final saved = await MeterReadingApi.submit(
          roomId: roomId,
          serviceId: serviceId,
          billingMonth: billingMonth,
          newReading: newReading,
          base64Image: base64Image,
          mimeType: mimeType,
          performedAt: performedAt,
        );
        // Số mới đã lên máy chủ: bỏ số cũ còn chờ để nó không đè lại.
        try {
          await Outbox.removeByKey(key);
        } catch (e) {
          debugPrint('[OUTBOX] Không bỏ được mục cũ: $e');
        }
        return saved;
      } on ApiException catch (e) {
        if (!e.isNetworkError || ApiClient.session != session || !await _trySave(save)) rethrow;
        return null;
      }
    });
  }

  static Future<MaintenanceTicketResult?> createTicket({
    required int roomId,
    required String description,
    required String category,
    required String priority,
    List<XFile> photos = const [],
  }) async {
    registerSenders();
    final performedAt = _deviceTime(DateTime.now());
    // Cùng một mã cho lần gửi đầu và các lần gửi lại, để máy chủ không tạo phiếu trùng.
    final requestId = newOutboxId();
    final files = await _readPhotos(photos);
    final payload = <String, dynamic>{
      'roomId': roomId,
      'description': description,
      'category': category,
      'priority': priority,
      'clientRequestId': requestId,
      'performedAt': performedAt,
    };

    Future<void> save() => Outbox.enqueue(
          id: requestId,
          kind: ticketKind,
          dedupeKey: requestId,
          title: 'Báo sự cố: ${kMaintenanceCategories[category] ?? category}',
          payload: payload,
          files: files,
        );

    if (_knownOffline) {
      await _saveOrFail(save);
      return null;
    }
    final session = ApiClient.session;
    try {
      return await _postTicket(payload, files);
    } on ApiException catch (e) {
      if (!e.isNetworkError || ApiClient.session != session || !await _trySave(save)) rethrow;
      return null;
    }
  }

  /// Hoàn thành phiếu sửa chữa, ngữ nghĩa giống [createTicket].
  static Future<MaintenanceTicketResult?> completeTicket({
    required int ticketId,
    required String title,
    String note = '',
    int? deviceId,
    int quantity = 1,
    List<XFile> photos = const [],
  }) async {
    registerSenders();
    final performedAt = _deviceTime(DateTime.now());
    final requestId = newOutboxId();
    final files = await _readPhotos(photos);
    final payload = <String, dynamic>{
      'ticketId': ticketId,
      'note': note,
      'usedDeviceId': deviceId,
      'usedQuantity': deviceId == null ? null : quantity,
      'clientRequestId': requestId,
      'performedAt': performedAt,
    };

    Future<void> save() => Outbox.enqueue(
          id: requestId,
          kind: completeKind,
          dedupeKey: completeKey(ticketId),
          title: title,
          payload: payload,
          files: files,
        );

    if (_knownOffline) {
      await _saveOrFail(save);
      return null;
    }
    final session = ApiClient.session;
    try {
      return await _postComplete(payload, files);
    } on ApiException catch (e) {
      if (!e.isNetworkError || ApiClient.session != session || !await _trySave(save)) rethrow;
      return null;
    }
  }

  static Future<List<OutboxFile>> _readPhotos(List<XFile> photos) async {
    final files = <OutboxFile>[];
    for (var i = 0; i < photos.length; i++) {
      final name = photos[i].name;
      files.add(OutboxFile(name: name.isEmpty ? 'anh_${i + 1}.jpg' : name, bytes: await photos[i].readAsBytes()));
    }
    return files;
  }

  static List<http.MultipartFile> _multipart(List<OutboxFile> files) =>
      [for (final f in files) http.MultipartFile.fromBytes('files', f.bytes, filename: f.name)];

  static Future<bool> _trySave(Future<void> Function() save) async {
    try {
      await save();
      return true;
    } catch (e) {
      debugPrint('[OUTBOX] Không lưu được vào hàng đợi: $e');
      return false;
    }
  }

  /// Không lưu được thì phải báo lỗi mạng, không được để người dùng tưởng đã lưu.
  static Future<void> _saveOrFail(Future<void> Function() save) async {
    if (!await _trySave(save)) throw const ApiException(ApiMessages.network, isNetworkError: true);
  }

  static Future<MaintenanceTicketResult> _postTicket(Map<String, dynamic> p, List<OutboxFile> files) =>
      MaintenanceService.createTicket(
        roomId: p['roomId'] as int,
        description: p['description'] as String,
        category: p['category'] as String,
        priority: p['priority'] as String,
        clientRequestId: p['clientRequestId'] as String,
        performedAt: p['performedAt'] as String?,
        files: _multipart(files),
      );

  static Future<MaintenanceTicketResult> _postComplete(Map<String, dynamic> p, List<OutboxFile> files) =>
      MaintenanceService.complete(
        p['ticketId'] as int,
        note: p['note'] as String?,
        usedDeviceId: p['usedDeviceId'] as int?,
        usedQuantity: p['usedQuantity'] as int?,
        clientRequestId: p['clientRequestId'] as String,
        performedAt: p['performedAt'] as String?,
        files: _multipart(files),
      );

  /// Mục do bản cũ lưu chưa có giờ thao tác: lấy giờ tạo mục.
  static Map<String, dynamic> _withTime(OutboxItem item) =>
      {'performedAt': _deviceTime(item.createdAt), ...item.payload};

  static Future<void> _sendTicket(OutboxItem item, List<OutboxFile> files) async {
    await _postTicket(_withTime(item), files);
  }

  static Future<void> _sendComplete(OutboxItem item, List<OutboxFile> files) async {
    await _postComplete(item.payload, files);
  }

  static Future<void> _sendGate(OutboxItem item, List<OutboxFile> files) async {
    await ApiClient.post('/api/gate/access-logs', body: item.payload);
  }

  static Future<void> _sendMeter(OutboxItem item, List<OutboxFile> files) async {
    final p = _withTime(item);
    await MeterReadingApi.submit(
      roomId: p['roomId'] as int,
      serviceId: p['serviceId'] as int,
      billingMonth: p['billingMonth'] as String,
      newReading: (p['newReading'] as num).toDouble(),
      base64Image: files.isEmpty ? null : base64Encode(files.first.bytes),
      mimeType: p['mimeType'] as String?,
      performedAt: p['performedAt'] as String?,
      timeout: queueTimeout,
    );
  }
}
