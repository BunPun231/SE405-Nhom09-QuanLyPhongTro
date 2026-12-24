import '../network/api_client.dart';
import 'motel_service.dart';

class ContractResult {
  final int id;
  final String? contractCode;
  final String tenantId;
  final int roomId;
  final String primaryResidentUserId;
  final String startDate;
  final String endDate;
  final double rentPrice;
  final double depositAmount;
  final String depositStatus; // UNPAID | PAID | REFUNDED | DEDUCTED | HOLDING | PENDING
  final String status; // ACTIVE | DRAFT | PENDING_LIQUIDATION | LIQUIDATED | CANCELED | CANCELLED
  final String? billingDate;
  final int? billingCycleDay;
  final int? paymentCycleMonths;
  final String? intendedMoveOutDate;
  final String? pdfUrl;
  final String? createdAt;
  final String? updatedAt;
  final String? notes;
  final List<String>? residentUserIds;

  ContractResult({
    required this.id,
    this.contractCode,
    required this.tenantId,
    required this.roomId,
    required this.primaryResidentUserId,
    required this.startDate,
    required this.endDate,
    required this.rentPrice,
    required this.depositAmount,
    required this.depositStatus,
    required this.status,
    this.billingDate,
    this.billingCycleDay,
    this.paymentCycleMonths,
    this.intendedMoveOutDate,
    this.pdfUrl,
    this.createdAt,
    this.updatedAt,
    this.notes,
    this.residentUserIds,
  });

  factory ContractResult.fromJson(Map<String, dynamic> json) {
    return ContractResult(
      id: json['id'] ?? 0,
      contractCode: json['contractCode'],
      tenantId: json['tenantId'] ?? '',
      roomId: json['roomId'] ?? 0,
      primaryResidentUserId: json['primaryResidentUserId'] ?? '',
      startDate: json['startDate'] ?? '',
      endDate: json['endDate'] ?? '',
      rentPrice: (json['rentPrice'] as num?)?.toDouble() ?? 0,
      depositAmount: (json['depositAmount'] as num?)?.toDouble() ?? 0,
      depositStatus: json['depositStatus'] ?? 'PENDING',
      status: json['status'] ?? 'ACTIVE',
      billingDate: json['billingDate'],
      billingCycleDay: json['billingCycleDay'],
      paymentCycleMonths: json['paymentCycleMonths'],
      intendedMoveOutDate: json['intendedMoveOutDate'],
      pdfUrl: json['pdfUrl'],
      createdAt: json['createdAt'],
      updatedAt: json['updatedAt'],
      notes: json['notes'],
      residentUserIds: (json['residentUserIds'] as List<dynamic>?)?.map((e) => e.toString()).toList(),
    );
  }
}

class ContractAppendixResult {
  final int id;
  final int contractId;
  final String type; // RENEW | PRICE_CHANGE | MOVE_OUT_NOTICE | MANUAL_CLAUSE
  final String? effectiveDate;
  final String? newEndDate;
  final double? newRentPrice;
  final String? intendedMoveOutDate;
  final String? metadata;
  final String createdAt;

  ContractAppendixResult({
    required this.id,
    required this.contractId,
    required this.type,
    this.effectiveDate,
    this.newEndDate,
    this.newRentPrice,
    this.intendedMoveOutDate,
    this.metadata,
    required this.createdAt,
  });

  factory ContractAppendixResult.fromJson(Map<String, dynamic> json) {
    return ContractAppendixResult(
      id: json['id'] ?? 0,
      contractId: json['contractId'] ?? 0,
      type: json['type'] ?? '',
      effectiveDate: json['effectiveDate'],
      newEndDate: json['newEndDate'],
      newRentPrice: (json['newRentPrice'] as num?)?.toDouble(),
      intendedMoveOutDate: json['intendedMoveOutDate'],
      metadata: json['metadata'],
      createdAt: json['createdAt'] ?? '',
    );
  }
}

class ContractDetailResult {
  final int id;
  final String tenantId;
  final int roomId;
  final int? motelId;
  final String primaryResidentUserId;
  final double rentPrice;
  final String startDate;
  final String endDate;
  final double depositAmount;
  final String depositStatus;
  final String status;
  final String? billingDate;
  final int? billingCycleDay;
  final int? paymentCycleMonths;
  final String? intendedMoveOutDate;
  final String? pdfUrl;
  final String? createdAt;
  final List<String> residentUserIds;
  final int appendicesCount;
  final String? roomNumber;

  ContractDetailResult({
    required this.id,
    required this.tenantId,
    required this.roomId,
    this.motelId,
    required this.primaryResidentUserId,
    required this.rentPrice,
    required this.startDate,
    required this.endDate,
    required this.depositAmount,
    required this.depositStatus,
    required this.status,
    this.billingDate,
    this.billingCycleDay,
    this.paymentCycleMonths,
    this.intendedMoveOutDate,
    this.pdfUrl,
    this.createdAt,
    required this.residentUserIds,
    this.appendicesCount = 0,
    this.roomNumber,
  });

  factory ContractDetailResult.fromJson(Map<String, dynamic> json) {
    return ContractDetailResult(
      id: json['id'] ?? 0,
      tenantId: json['tenantId'] ?? '',
      roomId: json['roomId'] ?? 0,
      motelId: json['motelId'],
      primaryResidentUserId: json['primaryResidentUserId'] ?? '',
      rentPrice: (json['rentPrice'] as num?)?.toDouble() ?? 0,
      startDate: json['startDate'] ?? '',
      endDate: json['endDate'] ?? '',
      depositAmount: (json['depositAmount'] as num?)?.toDouble() ?? 0,
      depositStatus: json['depositStatus'] ?? 'PENDING',
      status: json['status'] ?? 'ACTIVE',
      billingDate: json['billingDate'],
      billingCycleDay: json['billingCycleDay'],
      paymentCycleMonths: json['paymentCycleMonths'],
      intendedMoveOutDate: json['intendedMoveOutDate'],
      pdfUrl: json['pdfUrl'],
      createdAt: json['createdAt'],
      residentUserIds: (json['residentUserIds'] as List<dynamic>? ?? []).map((e) => e.toString()).toList(),
      appendicesCount: json['appendicesCount'] ?? 0,
      roomNumber: json['roomNumber'],
    );
  }
}

typedef ContractApiService = ContractService;

class ContractService {
  /// UC40: List all contracts for current tenant — GET /api/contracts
  static Future<List<ContractResult>> listAll() async {
    final data = await ApiClient.get('/api/contracts');
    if (data is List) {
      return data.map((e) => ContractResult.fromJson(e as Map<String, dynamic>)).toList();
    }
    return [];
  }

  /// List contracts by Motel — GET /api/contracts/motels/{motelId}
  static Future<PageResponse<ContractResult>> listByMotel(
    int motelId, {
    String? status,
    bool expiring = false,
    int page = 0,
    int size = 20,
  }) async {
    final data = await ApiClient.get('/api/contracts/motels/$motelId', params: {
      if (status != null && status != 'ALL') 'status': status,
      if (expiring) 'expiring': true,
      'page': page,
      'size': size,
    });
    return PageResponse.fromJson(data as Map<String, dynamic>, ContractResult.fromJson);
  }

  /// List contracts with compatibility wrapper
  static Future<PageResponse<ContractResult>> list({int? roomId, String? status, int page = 0, int size = 50}) async {
    final data = await ApiClient.get('/api/contracts');
    if (data is List) {
      final all = data.map((e) => ContractResult.fromJson(e as Map<String, dynamic>)).toList();
      final filtered = all.where((c) {
        if (status != null && status != 'ALL' && c.status != status) return false;
        if (roomId != null && c.roomId != roomId) return false;
        return true;
      }).toList();
      return PageResponse(
        content: filtered,
        totalElements: filtered.length,
        totalPages: 1,
        size: size,
        number: page,
      );
    }
    return PageResponse(content: [], totalElements: 0, totalPages: 0, size: size, number: page);
  }

  /// List active contracts — GET /api/contracts/active (MANAGER/ADMIN)
  static Future<List<ContractResult>> listActive() async {
    final data = await ApiClient.get('/api/contracts/active');
    return (data as List<dynamic>).map((e) => ContractResult.fromJson(e as Map<String, dynamic>)).toList();
  }

  /// List contracts of the current resident — GET /api/contracts/resident/{userId}
  static Future<List<ContractResult>> listMine({bool activeOnly = true}) async {
    final userId = ApiClient.userId;
    if (userId == null || userId.isEmpty) {
      throw Exception('Missing user session');
    }
    final data = await ApiClient.get('/api/contracts/resident/$userId');
    final contracts = (data as List<dynamic>)
        .map((e) => ContractResult.fromJson(e as Map<String, dynamic>))
        .toList();
    if (!activeOnly) return contracts;
    return contracts.where((c) => c.status.toUpperCase() == 'ACTIVE').toList();
  }

  /// Get contract summary by ID — GET /api/contracts/{id}
  static Future<ContractResult> get(int id) async {
    final data = await ApiClient.get('/api/contracts/$id');
    return ContractResult.fromJson(data as Map<String, dynamic>);
  }

  /// Get detailed contract by ID — GET /api/contracts/{id}/detail
  static Future<ContractDetailResult> getDetail(int id) async {
    final data = await ApiClient.get('/api/contracts/$id/detail');
    return ContractDetailResult.fromJson(data as Map<String, dynamic>);
  }

  /// Tên phòng của hợp đồng để hiển thị cho khách thuê, ví dụ "Phòng P.101".
  /// Không lấy được số phòng thì trả "Phòng của bạn", không bao giờ hiện ID phòng.
  static Future<String> roomLabelOf(int contractId) async {
    try {
      return roomLabel((await getDetail(contractId)).roomNumber);
    } catch (_) {
      return roomLabel(null);
    }
  }

  static String roomLabel(String? roomNumber) {
    final number = roomNumber?.trim() ?? '';
    if (number.isEmpty) return 'Phòng của bạn';
    return RegExp(r'^[Pp]').hasMatch(number) ? 'Phòng $number' : 'Phòng P.$number';
  }

  /// Create contract — POST /api/contracts
  static Future<ContractResult> create(Map<String, dynamic> body) async {
    final data = await ApiClient.post('/api/contracts', body: body);
    return ContractResult.fromJson(data as Map<String, dynamic>);
  }

  /// Add appendix (Gia hạn, điều chỉnh giá, phụ lục) — POST /api/contracts/{id}/adjustments
  static Future<ContractAppendixResult> addAppendix(int contractId, Map<String, dynamic> body) async {
    final data = await ApiClient.post('/api/contracts/$contractId/adjustments', body: body);
    return ContractAppendixResult.fromJson(data as Map<String, dynamic>);
  }

  /// Collect deposit — POST /api/contracts/{id}/deposit/collect
  static Future<ContractResult> collectDeposit(int contractId) async {
    final data = await ApiClient.post('/api/contracts/$contractId/deposit/collect');
    return ContractResult.fromJson(data as Map<String, dynamic>);
  }

  /// Tính quyết toán thanh lý — POST /api/v1/settlements/calculate
  static Future<SettlementCalcResult> calculateSettlement({
    required int contractId,
    required String moveOutDate,
    double? finalElectricReading,
    double? finalWaterReading,
    List<DamageItemInput> damages = const [],
  }) async {
    final data = await ApiClient.post('/api/v1/settlements/calculate', body: {
      'contractId': contractId,
      'moveOutDate': moveOutDate,
      if (finalElectricReading != null) 'finalElectricReading': finalElectricReading,
      if (finalWaterReading != null) 'finalWaterReading': finalWaterReading,
      'damages': damages.map((d) => d.toJson()).toList(),
    });
    return SettlementCalcResult.fromJson(data as Map<String, dynamic>);
  }

  /// Tiền cọc mặc định khi lập hợp đồng = giá thuê × % cọc của khu trọ (chưa đặt % thì tính 100%), giống web.
  static double defaultDeposit(double rentPrice, double? depositPercent) =>
      (rentPrice * (depositPercent ?? 100) / 100).roundToDouble();

  /// Hóa đơn tất toán đã xuất của hợp đồng — GET /api/v1/settlements/contract/{contractId}
  /// Trả về null nếu hợp đồng chưa có hóa đơn tất toán (ví dụ mới chỉ báo ngày chuyển đi).
  static Future<SettlementCalcResult?> getSettlement(int contractId) async {
    try {
      final data = await ApiClient.get('/api/v1/settlements/contract/$contractId');
      return data is Map<String, dynamic> ? SettlementCalcResult.fromJson(data) : null;
    } on ApiException catch (e) {
      if (e.status == 404) return null;
      rethrow;
    }
  }

  /// Xác nhận thanh lý — POST /api/v1/settlements/{contractId}/confirm
  static Future<SettlementConfirmResult> confirmSettlement({
    required int contractId,
    required String moveOutDate,
    double? finalElectricReading,
    double? finalWaterReading,
    List<DamageItemInput> damages = const [],
  }) async {
    final data = await ApiClient.post('/api/v1/settlements/$contractId/confirm', body: {
      'moveOutDate': moveOutDate,
      if (finalElectricReading != null) 'finalElectricReading': finalElectricReading,
      if (finalWaterReading != null) 'finalWaterReading': finalWaterReading,
      'damages': damages.map((d) => d.toJson()).toList(),
    });
    return SettlementConfirmResult.fromJson(data as Map<String, dynamic>);
  }

  /// Cancel contract — POST /api/contracts/{id}/cancel
  static Future<ContractResult> cancel(int contractId, {String? reason}) async {
    final data = await ApiClient.post(
      '/api/contracts/$contractId/cancel',
      params: reason != null ? {'reason': reason} : null,
    );
    return ContractResult.fromJson(data as Map<String, dynamic>);
  }

  /// Get appendices — GET /api/contracts/{id}/appendices
  static Future<PageResponse<ContractAppendixResult>> getAppendices(int contractId, {int page = 0, int size = 20}) async {
    final data = await ApiClient.get('/api/contracts/$contractId/appendices', params: {
      'page': page,
      'size': size,
    });
    return PageResponse.fromJson(data as Map<String, dynamic>, ContractAppendixResult.fromJson);
  }
}

/// Khoản đền bù hư hại khi thanh lý (mirror DamageItemInput).
class DamageItemInput {
  String itemName;
  double penaltyFee;
  DamageItemInput({this.itemName = '', this.penaltyFee = 0});

  Map<String, dynamic> toJson() => {'itemName': itemName, 'penaltyFee': penaltyFee};
}

/// Kết quả tính quyết toán (mirror SettlementResult).
class SettlementCalcResult {
  final double deposit;
  final double currentDebt;
  final double proRatedRent;
  final double finalUtilities;
  final double repairFees;
  final double netAmount;

  /// Chỉ có khi hóa đơn tất toán đã được xuất (lấy từ [ContractService.getSettlement]).
  final int? settlementInvoiceId;
  final double totalAmount;
  final double balanceDeduction;
  final double remainingAmount;
  final List<SettlementLine> details;

  SettlementCalcResult({
    required this.deposit,
    required this.currentDebt,
    required this.proRatedRent,
    required this.finalUtilities,
    required this.repairFees,
    required this.netAmount,
    this.settlementInvoiceId,
    this.totalAmount = 0,
    this.balanceDeduction = 0,
    this.remainingAmount = 0,
    this.details = const [],
  });

  factory SettlementCalcResult.fromJson(Map<String, dynamic> j) {
    double n(String k) => (j[k] as num?)?.toDouble() ?? 0;
    return SettlementCalcResult(
      deposit: n('deposit'),
      currentDebt: n('currentDebt'),
      proRatedRent: n('proRatedRent'),
      finalUtilities: n('finalUtilities'),
      repairFees: n('repairFees'),
      netAmount: n('netAmount'),
      settlementInvoiceId: (j['settlementInvoiceId'] as num?)?.toInt(),
      totalAmount: n('totalAmount'),
      balanceDeduction: n('balanceDeduction'),
      remainingAmount: n('remainingAmount'),
      details: [
        for (final d in (j['details'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>())
          SettlementLine(d['description'] ?? '', (d['lineTotal'] as num?)?.toDouble() ?? 0),
      ],
    );
  }
}

/// Một khoản phí trong hóa đơn tất toán.
class SettlementLine {
  final String description;
  final double amount;
  const SettlementLine(this.description, this.amount);
}

/// Kết quả xác nhận tất toán (mirror SettlementConfirmationResult).
class SettlementConfirmResult {
  final String contractStatus;

  /// Số tiền khách còn phải đóng trên hóa đơn tất toán sau khi trừ cọc.
  final double remainingAmount;
  final double refundAmount;

  SettlementConfirmResult({required this.contractStatus, required this.remainingAmount, required this.refundAmount});

  /// Còn nợ hóa đơn tất toán nên hợp đồng chưa thanh lý; hệ thống tự thanh lý khi hóa đơn được thu đủ.
  bool get awaitingPayment => contractStatus == 'PENDING_LIQUIDATION';

  factory SettlementConfirmResult.fromJson(Map<String, dynamic> j) => SettlementConfirmResult(
        contractStatus: j['contractStatus'] ?? '',
        remainingAmount: (j['settlementInvoice']?['remainingAmount'] as num?)?.toDouble() ?? 0,
        refundAmount: (j['refundTransaction']?['amount'] as num?)?.toDouble() ?? 0,
      );
}
