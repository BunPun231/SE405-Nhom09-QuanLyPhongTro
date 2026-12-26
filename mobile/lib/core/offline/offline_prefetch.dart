import 'package:flutter/foundation.dart';

import '../models/app_models.dart';
import '../services/contract_service.dart';
import '../services/invoice_service.dart';
import '../services/meter_reading_service.dart';
import '../services/motel_service.dart';
import '../services/report_service.dart';
import '../services/resident_service.dart';
import '../services/service_service.dart';
import 'offline_cache.dart';

/// Khi đang có mạng, tải sẵn các danh sách chính để xem được offline cả những màn
/// chưa mở. Mỗi lần gọi phải giống hệt cách màn hình gọi (cùng hàm, cùng tham số),
/// vì bản lưu được tìm theo đúng đường dẫn và tham số.
class OfflinePrefetch {
  OfflinePrefetch._();

  /// Số khu trọ tối đa được tải sẵn, để không gửi quá nhiều request lúc mở app.
  static const maxMotels = 5;
  static const minInterval = Duration(minutes: 10);

  static DateTime? _lastRun;
  static bool _running = false;

  static Future<void> run(UserRole role) async {
    if (kIsWeb || !OfflineCache.isReady || _running) return;
    final last = _lastRun;
    if (last != null && DateTime.now().difference(last) < minInterval) return;
    _running = true;
    _lastRun = DateTime.now();
    try {
      switch (role) {
        case UserRole.manager:
          await _manager();
          break;
        case UserRole.tenant:
          await _tenant();
          break;
        default:
          break;
      }
    } finally {
      _running = false;
    }
  }

  /// Gọi [load]; trả false nếu đang offline (lúc đó dừng tải sẵn, vì chỉ đọc lại bản lưu).
  static Future<bool> _step(Future<Object?> Function() load) async {
    try {
      await load();
    } catch (_) {
      // Một danh sách lỗi (vd. không có quyền) không chặn các danh sách khác.
    }
    return OfflineStatus.savedAt.value == null;
  }

  static Future<void> _manager() async {
    // manager_dashboard_screen
    if (!await _step(ReportService.getDashboardSummary)) return;

    // manager_rooms_screen, manager_contracts_screen, manager_invoices_screen
    PageResponse<MotelResult>? motels;
    if (!await _step(() async => motels = await MotelService.list())) return;
    await _step(() => MotelService.list(size: 100));
    await _step(() => MotelService.list(size: 50));

    for (final m in (motels?.content ?? const <MotelResult>[]).take(maxMotels)) {
      if (!await _step(() => RoomService.list(m.id))) return; // phòng
      await _step(() => RoomService.list(m.id, size: 500)); // hợp đồng
      await _step(() => RoomService.list(m.id, size: 200)); // hóa đơn
      await _step(() => RoomService.list(m.id, size: 300)); // chỉ số
      await _step(() => ServiceService.list(m.id));
      await _step(() => ContractService.listByMotel(m.id));
    }

    // manager_invoices_screen (mặc định: mọi khu, mọi trạng thái, mọi kỳ)
    await _step(() => InvoiceService.list(status: '', page: 0, size: InvoiceService.pageSize));
    // manager_tenants_screen, manager_contracts_screen
    await _step(() => ResidentService.search());
    await _step(() => ResidentService.list(page: 0, size: 100));
    // manager_utility_reading_screen
    await _step(() => MeterReadingApi.list(size: 2000));
  }

  static Future<void> _tenant() async {
    List<ContractResult> active = const [];
    if (!await _step(() async => active = await ContractService.listMine())) return;
    List<ContractResult> all = const [];
    await _step(() async => all = await ContractService.listMine(activeOnly: false));

    final ids = {...active.map((c) => c.id), ...all.map((c) => c.id)};
    for (final id in ids) {
      if (!await _step(() => ContractService.getDetail(id))) return;
    }

    // tenant_home_screen, tenant_invoices_screen
    await _step(() => InvoiceService.listMine());
    await _step(() => InvoiceService.listMine(status: '', page: 0, size: InvoiceService.pageSize));

    // tenant_utility_reading_screen
    if (active.isNotEmpty) {
      final contract = active.first;
      try {
        final motelId = (await ContractService.getDetail(contract.id)).motelId;
        if (motelId != null) await _step(() => ServiceService.listByRoom(motelId, contract.roomId));
      } catch (_) {}
      await _step(() => MeterReadingApi.list(roomId: contract.roomId));
    }
  }
}
