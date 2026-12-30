import 'package:flutter/foundation.dart';

import '../models/app_models.dart';
import '../network/api_client.dart';
import '../services/contract_service.dart';
import '../services/device_service.dart';
import '../services/invoice_service.dart';
import '../services/maintenance_service.dart';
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
  static const minInterval = Duration(minutes: 5);

  /// Lần gần nhất tải sẵn trọn vẹn, và phiên của lần đó.
  static DateTime? _lastRun;
  static int? _lastSession;

  /// Phiên đang được tải sẵn, null nếu không có lượt nào đang chạy.
  static int? _runningSession;

  /// [force] (hẹn giờ định kỳ) thì bỏ qua [minInterval].
  static Future<void> run(UserRole role, {bool force = false}) async {
    if (kIsWeb || !OfflineCache.isReady || ApiClient.accessToken == null) return;
    final session = ApiClient.session;
    if (_runningSession == session) return;
    final last = _lastRun;
    // Đăng xuất, hết phiên hoặc đổi tài khoản thì không tính lần tải trước.
    if (!force && last != null && _lastSession == session && DateTime.now().difference(last) < minInterval) return;
    _runningSession = session;
    final quiet = OfflineQuiet();

    /// Gọi [load]; mất mạng hoặc hết phiên thì dừng cả lượt.
    Future<void> step(Future<Object?> Function() load) async {
      void check() {
        if (quiet.wentOffline || ApiClient.accessToken == null || ApiClient.session != session) {
          throw const _Stopped();
        }
      }

      check();
      try {
        await load();
      } catch (_) {
        // Một danh sách lỗi (vd. không có quyền) không chặn các danh sách khác.
      }
      check();
    }

    try {
      await quiet.run(() async {
        switch (role) {
          case UserRole.manager:
            await _manager(step);
            break;
          case UserRole.tenant:
            await _tenant(step);
            break;
          case UserRole.technician:
            await _technician(step);
            break;
          default:
            break;
        }
      });
      _lastRun = DateTime.now();
      _lastSession = session;
    } on _Stopped {
      // Chưa tải xong: để lần sau tải lại ngay.
    } finally {
      if (_runningSession == session) _runningSession = null;
    }
  }

  static Future<void> _manager(_Step step) async {
    // manager_dashboard_screen
    await step(ReportService.getDashboardSummary);

    // manager_rooms_screen, manager_contracts_screen, manager_invoices_screen
    PageResponse<MotelResult>? motels;
    await step(() async => motels = await MotelService.list());
    await step(() => MotelService.list(size: 100));
    await step(() => MotelService.list(size: 50));

    for (final m in (motels?.content ?? const <MotelResult>[]).take(maxMotels)) {
      await step(() => RoomService.list(m.id)); // phòng
      await step(() => RoomService.list(m.id, size: 500)); // hợp đồng
      await step(() => RoomService.list(m.id, size: 200)); // hóa đơn
      await step(() => RoomService.list(m.id, size: 300)); // chỉ số
      await step(() => ServiceService.list(m.id));
      await step(() => ContractService.listByMotel(m.id));
      // manager_maintenance_screen, manager_devices_screen
      await step(() => MaintenanceService.listByMotel(m.id, size: 100));
      await step(() => DeviceService.list(m.id));
    }

    // manager_contracts_screen (nhiều khu: mặc định xem tất cả)
    if ((motels?.content.length ?? 0) > 1) await step(ContractService.listAll);

    // manager_invoices_screen (mặc định: mọi khu, mọi trạng thái, mọi kỳ)
    await step(() => InvoiceService.list(status: '', page: 0, size: InvoiceService.pageSize));
    // manager_tenants_screen
    await step(() async {
      final residents = await ResidentService.search();
      await InvoiceService.getResidentBalances(residents.content.map((r) => r.userId).toList());
    });
    // manager_contracts_screen: tải mọi trang khách thuê (tối đa 10) để lấy tên.
    var page = 0;
    var totalPages = 1;
    while (page < totalPages && page < 10) {
      await step(() async => totalPages = (await ResidentService.list(page: page, size: 100)).totalPages);
      page++;
    }
    // manager_utility_reading_screen. Dịch vụ từng phòng (mỗi phòng một request) không tải sẵn.
    await step(() => MeterReadingApi.list(size: 2000));
  }

  static Future<void> _technician(_Step step) async {
    // technician_tasks_screen, technician_equipment_screen
    var tasks = const <MaintenanceTicketResult>[];
    await step(() async => tasks = (await MaintenanceService.listMyTasks(size: 100)).content);
    final motelIds = tasks.map((t) => t.motelId).whereType<int>().toSet().toList()..sort();
    for (final id in motelIds.take(maxMotels)) {
      await step(() => DeviceService.list(id));
    }
  }

  static Future<void> _tenant(_Step step) async {
    // tenant_maintenance_screen: không có danh sách này thì không báo sự cố offline được.
    await step(() => MaintenanceService.listMine());
    List<ContractResult> active = const [];
    await step(() async => active = await ContractService.listMine());
    List<ContractResult> all = const [];
    await step(() async => all = await ContractService.listMine(activeOnly: false));

    final details = <int, ContractDetailResult>{};
    for (final id in {...active.map((c) => c.id), ...all.map((c) => c.id)}) {
      await step(() async => details[id] = await ContractService.getDetail(id));
    }

    // tenant_home_screen, tenant_invoices_screen
    await step(() => InvoiceService.listMine());
    await step(() => InvoiceService.listMine(status: '', page: 0, size: InvoiceService.pageSize));

    // tenant_utility_reading_screen
    if (active.isNotEmpty) {
      final contract = active.first;
      final detail = details[contract.id];
      final motelId = detail?.motelId;
      if (motelId != null) {
        // Chi tiết hợp đồng thiếu số phòng thì màn hình hỏi thêm phòng.
        if ((detail?.roomNumber?.trim() ?? '').isEmpty) {
          await step(() => RoomService.get(motelId, contract.roomId));
        }
        await step(() => ServiceService.listByRoom(motelId, contract.roomId));
      }
      await step(() => MeterReadingApi.list(roomId: contract.roomId));
    }
  }
}

typedef _Step = Future<void> Function(Future<Object?> Function() load);

/// Dừng lượt tải sẵn (mất mạng hoặc hết phiên).
class _Stopped implements Exception {
  const _Stopped();
}
