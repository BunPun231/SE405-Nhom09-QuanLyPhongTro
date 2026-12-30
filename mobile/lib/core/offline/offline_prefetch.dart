import 'package:flutter/foundation.dart';

import '../models/app_models.dart';
import '../network/api_client.dart';
import '../services/admin_service.dart';
import '../services/contract_service.dart';
import '../services/device_service.dart';
import '../services/invoice_service.dart';
import '../services/maintenance_service.dart';
import '../services/meter_reading_service.dart';
import '../services/motel_service.dart';
import '../services/report_service.dart';
import '../services/resident_service.dart';
import '../services/service_service.dart';
import '../services/settlement_service.dart';
import '../services/technician_service.dart';
import '../services/user_service.dart';
import 'offline_answers.dart';
import 'offline_cache.dart';
import 'offline_images.dart';

/// Khi đang có mạng, tải sẵn dữ liệu của mọi màn để xem được cả app khi mất mạng, kể cả
/// những màn chưa mở. Bộ lọc, tìm kiếm và trang sau do [OfflineAnswers] trả lời. Mỗi lần gọi phải giống hệt cách màn hình gọi (cùng hàm, cùng tham số),
/// vì bản lưu được tìm theo đúng đường dẫn và tham số.
class OfflinePrefetch {
  OfflinePrefetch._();

  static const maxMotels = 50;
  static const maxPages = 100;

  /// Nhật ký thao tác dài vô hạn: chỉ giữ 10 trang (200 dòng) mới nhất.
  static const maxLogPages = 10;
  static const maxImages = 300;
  static const _parallel = 4;

  /// Dữ liệu chi tiết vừa tải trong khoảng này thì không hỏi lại máy chủ.
  static const detailMaxAge = Duration(minutes: 15);
  static const closedInvoiceMaxAge = Duration(hours: 24);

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
    Future<void> step(Future<void> Function() load) async {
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
            await _manager(step, quiet);
            break;
          case UserRole.tenant:
            await _tenant(step, quiet);
            break;
          case UserRole.technician:
            await _technician(step, quiet);
            break;
          case UserRole.admin:
            await _admin(step, quiet);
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

  static Future<void> _manager(_Step step, OfflineQuiet quiet) async {
    // manager_dashboard_screen
    await step(ReportService.getDashboardSummary);

    // manager_rooms_screen, manager_contracts_screen, manager_invoices_screen
    PageResponse<MotelResult>? firstMotels;
    await step(() async => firstMotels = await MotelService.list());
    var motels = firstMotels?.content ?? const <MotelResult>[];
    await step(() async => motels = (await MotelService.list(size: OfflineAnswers.pageSize)).content);
    await step(() => MotelService.list(size: 50));
    motels = motels.take(maxMotels).toList();

    final rooms = <RoomResult>[];
    final contractIds = <int>{};
    final devices = <DeviceResult>[];
    final imageUrls = <String>{};
    for (final m in motels) {
      await step(() => RoomService.list(m.id)); // phòng
      // hợp đồng, và bản gốc cho OfflineAnswers
      await step(() async => rooms.addAll((await RoomService.list(m.id, size: OfflineAnswers.roomPageSize)).content));
      await step(() => RoomService.list(m.id, size: 200)); // hóa đơn
      await step(() => RoomService.list(m.id, size: 300)); // chỉ số
      await step(() => ServiceService.list(m.id));
      await step(() => ContractService.listByMotel(m.id));
      final contracts = await _allPages(step, (page) async {
        final res = await ContractService.listByMotel(m.id, page: page, size: OfflineAnswers.pageSize);
        return (res.content, res.totalPages);
      });
      contractIds.addAll(contracts.map((c) => c.id));
      // manager_maintenance_screen, manager_devices_screen
      await step(() async {
        for (final t in (await MaintenanceService.listByMotel(m.id, size: 100)).content) {
          imageUrls.addAll(_ticketImages(t));
        }
      });
      await step(() async => devices.addAll((await DeviceService.list(m.id)).content));
    }

    // manager_contracts_screen (nhiều khu: mặc định xem tất cả)
    if (motels.length > 1) await step(ContractService.listAll);

    // manager_invoices_screen (mặc định: mọi khu, mọi trạng thái, mọi kỳ)
    await step(() => InvoiceService.list(status: '', page: 0, size: InvoiceService.pageSize));
    final invoices = await _allPages(step, (page) async {
      final res = await InvoiceService.list(page: page, size: OfflineAnswers.pageSize);
      return (res.content, res.totalPages);
    });
    // manager_tenants_screen
    await step(() async {
      final residents = await ResidentService.search();
      await InvoiceService.getResidentBalances(residents.content.map((r) => r.userId).toList());
    });
    final residents = await _allPages(step, (page) async {
      final res = await ResidentService.search(page: page, size: OfflineAnswers.pageSize);
      return (res.content, res.totalPages);
    });
    // manager_contracts_screen: tải mọi trang khách thuê (tối đa 10) để lấy tên.
    await _allPages(step, (page) async {
      final res = await ResidentService.list(page: page, size: 100);
      return (res.content, res.totalPages);
    }, maxPages: 10);
    // manager_utility_reading_screen, meter_history_view
    final readings = await _allReadings(step);
    // tenant_history_screen
    final former = await _allPages(step, (page) async {
      final res = await ResidentService.history(page: page, size: OfflineAnswers.pageSize);
      return (res.content, res.totalPages);
    });
    contractIds.addAll(former.map((r) => r.contractId).where((id) => id > 0));
    // manager_technicians_screen, account_widgets
    await step(() => TechnicianService.list());
    await step(() => UserService.getProfile());
    await _transactions(step);

    // ─── Từng phòng, từng hợp đồng, từng khách: nhiều request nên giãn cách theo [detailMaxAge] ───
    quiet.reuseFor = detailMaxAge;
    await _each(rooms, (r) async {
      // manager_utility_reading_screen, manager_services_screen
      await step(() => ServiceService.listByRoom(r.motelId, r.hashid.isNotEmpty ? r.hashid : r.id));
      await step(() => DeviceService.byRoom(r.motelId, r.id)); // manager_devices_screen
    });
    await _contractDetails(step, contractIds, imageUrls, settlement: true);
    // tenant_detail_screen
    await _each({...residents.map((r) => r.userId), ...former.map((r) => r.userId)}, (id) async {
      await step(() => ResidentService.overview(id));
      await step(() => InvoiceService.getResidentBalance(id));
    });
    await _each(devices, (d) => step(() => DeviceService.movementLogs(d.motelId, d.id)));
    // manager_reports_screen
    for (final m in motels) {
      for (final year in ReportService.years) {
        await step(() => ReportService.getRevenue(m.id, year));
      }
      await step(() => ReportService.getOccupancy(m.id));
      await step(() => ReportService.getDebt(m.id));
    }
    // manager_audit_log_screen
    await _allPages(step, (page) async {
      final res = await AuditService.listActivity(page: page);
      return (res.content, res.totalPages);
    }, maxPages: maxLogPages);
    await _invoiceDetails(step, quiet, invoices);

    imageUrls.addAll(readings.map((r) => r.imageUrl).whereType<String>());
    await _images(step, imageUrls);
  }

  static Future<void> _technician(_Step step, OfflineQuiet quiet) async {
    // technician_tasks_screen, technician_equipment_screen
    var tasks = const <MaintenanceTicketResult>[];
    await step(() async => tasks = (await MaintenanceService.listMyTasks(size: 100)).content);
    final motelIds = tasks.map((t) => t.motelId).whereType<int>().toSet().toList()..sort();
    final devices = <DeviceResult>[];
    for (final id in motelIds.take(maxMotels)) {
      await step(() async => devices.addAll((await DeviceService.list(id)).content));
    }
    await step(() => UserService.getProfile());

    quiet.reuseFor = detailMaxAge;
    await _each(devices, (d) => step(() => DeviceService.movementLogs(d.motelId, d.id)));
    await _images(step, {for (final t in tasks) ..._ticketImages(t)});
  }

  static Future<void> _tenant(_Step step, OfflineQuiet quiet) async {
    final imageUrls = <String>{};
    // tenant_maintenance_screen: không có danh sách này thì không báo sự cố offline được.
    await step(() async {
      for (final t in (await MaintenanceService.listMine()).content) {
        imageUrls.addAll(_ticketImages(t));
      }
    });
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
    final invoices = await _allPages(step, (page) async {
      final res = await InvoiceService.listMine(page: page, size: OfflineAnswers.pageSize);
      return (res.content, res.totalPages);
    });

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
      await step(() async {
        final readings = await MeterReadingApi.list(roomId: contract.roomId);
        imageUrls.addAll(readings.map((r) => r.imageUrl).whereType<String>());
      });
    }
    await step(() => UserService.getProfile());
    await _transactions(step);

    quiet.reuseFor = detailMaxAge;
    await _contractDetails(step, all.map((c) => c.id), imageUrls, settlement: false);
    await _invoiceDetails(step, quiet, invoices);
    await _images(step, imageUrls);
  }

  static Future<void> _admin(_Step step, OfflineQuiet quiet) async {
    // admin_dashboard_screen
    await step(() => AdminService.getManagers(size: 5));
    await step(() => AdminService.getManagers(status: 'ACTIVE', size: 1));
    await step(() => AdminService.getManagers(status: 'LOCKED', size: 1));
    // admin_users_screen
    await _allPages(step, (page) async {
      final res = await AdminService.getManagers(page: page, size: OfflineAnswers.pageSize);
      return (res.content, res.totalPages);
    });
    await step(() => UserService.getProfile());
    // manager_audit_log_screen (toàn hệ thống)
    quiet.reuseFor = detailMaxAge;
    await _allPages(step, (page) async {
      final res = await AuditService.list(page: page);
      return (res.content, res.totalPages);
    }, maxPages: maxLogPages);
  }

  // ─── Phần dùng chung ───

  /// contract_detail_screen
  static Future<void> _contractDetails(_Step step, Iterable<int> ids, Set<String> imageUrls,
          {required bool settlement}) =>
      _each(ids, (id) async {
        await step(() => ContractService.getDetail(id));
        await step(() async {
          for (final a in await ContractService.getAllAppendices(id)) {
            final url = a.isAttachment ? a.meta['url']?.toString() : null;
            if (url != null) imageUrls.add(url);
          }
        });
        await step(() => ContractService.listInvoices(id));
        if (settlement) await step(() => SettlementService.getStatus(id));
      });

  /// invoice_detail_sheet. Hóa đơn đã xong hầu như không đổi nên lâu mới hỏi lại.
  static Future<void> _invoiceDetails(_Step step, OfflineQuiet quiet, List<InvoiceResult> invoices) async {
    await _each(invoices.where((i) => i.isUnpaid), (i) => step(() => InvoiceService.get(i.id)));
    quiet.reuseFor = closedInvoiceMaxAge;
    await _each(invoices.where((i) => !i.isUnpaid), (i) => step(() => InvoiceService.get(i.id)));
    quiet.reuseFor = detailMaxAge;
  }

  /// transaction_history_screen, invoice_detail_sheet (lọc theo hóa đơn)
  static Future<void> _transactions(_Step step) => _allPages(step, (page) async {
        final res = await PaymentService.transactions(page: page, size: OfflineAnswers.pageSize);
        return (res.content, res.totalPages);
      });

  static Future<List<MeterReading>> _allReadings(_Step step) async {
    const size = OfflineAnswers.readingPageSize;
    final all = <MeterReading>[];
    for (var page = 0; page < maxPages; page++) {
      var count = 0;
      await step(() async {
        final readings = await MeterReadingApi.list(page: page, size: size);
        count = readings.length;
        all.addAll(readings);
      });
      if (count < size) break;
    }
    return all;
  }

  static List<String> _ticketImages(MaintenanceTicketResult t) =>
      [...t.beforeImages, for (final d in t.details) ...d.afterImages];

  static Future<void> _images(_Step step, Iterable<String> urls) =>
      _each(urls.take(maxImages), (url) => step(() => OfflineImages.prefetch(url)));

  /// Tải mọi trang của một danh sách.
  static Future<List<T>> _allPages<T>(_Step step, Future<(List<T>, int)> Function(int page) load,
      {int maxPages = OfflinePrefetch.maxPages}) async {
    final all = <T>[];
    var totalPages = 1;
    for (var page = 0; page < totalPages && page < maxPages; page++) {
      await step(() async {
        final (rows, pages) = await load(page);
        all.addAll(rows);
        totalPages = pages;
      });
    }
    return all;
  }

  /// Chạy [load] cho từng phần tử, mỗi lúc vài cái để không dồn request lên máy chủ.
  static Future<void> _each<T>(Iterable<T> items, Future<void> Function(T) load) async {
    final list = items.toList();
    for (var i = 0; i < list.length; i += _parallel) {
      await Future.wait(list.skip(i).take(_parallel).map(load));
    }
  }
}

typedef _Step = Future<void> Function(Future<void> Function() load);

/// Dừng lượt tải sẵn (mất mạng hoặc hết phiên).
class _Stopped implements Exception {
  const _Stopped();
}
