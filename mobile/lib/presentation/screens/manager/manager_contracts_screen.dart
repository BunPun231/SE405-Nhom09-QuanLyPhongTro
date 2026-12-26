import 'package:flutter/material.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/services/contract_service.dart';
import '../../../core/services/motel_service.dart';
import '../../../core/services/resident_service.dart';
import '../../../core/services/service_service.dart';

class ManagerContractsScreen extends StatefulWidget {
  /// Khi truyền [roomId], chỉ hiển thị hợp đồng của phòng đó và có thanh tiêu đề + nút quay lại
  /// (dùng cho nút "Xem hợp đồng" ở chi tiết phòng).
  final int? roomId;
  final String? roomLabel;

  const ManagerContractsScreen({Key? key, this.roomId, this.roomLabel}) : super(key: key);

  @override
  State<ManagerContractsScreen> createState() => _ManagerContractsScreenState();
}

class _ManagerContractsScreenState extends State<ManagerContractsScreen> {
  List<ContractResult> _contracts = [];
  bool _isLoading = true;
  String _selectedStatus = 'ALL';
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _loadContracts();
  }

  /// roomId -> phòng, dùng để hiển thị tên phòng (P.101) thay vì ID.
  Map<int, RoomResult> _rooms = {};
  Map<int, String> _motelNames = {};

  /// motelId -> % tiền cọc đã đặt ở khu trọ.
  Map<int, double?> _depositPercents = {};

  Future<void> _loadContracts() async {
    setState(() => _isLoading = true);
    try {
      final res = await ContractService.list();
      await _loadRooms();
      if (mounted) {
        setState(() {
          _contracts = res.content;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _loadRooms() async {
    try {
      final motels = (await MotelService.list(size: 100)).content;
      final rooms = <int, RoomResult>{};
      final names = <int, String>{};
      final percents = <int, double?>{};
      for (final m in motels) {
        names[m.id] = m.name;
        percents[m.id] = m.depositPercent;
        final page = await RoomService.list(m.id, size: 200);
        for (final r in page.content) {
          rooms[r.id] = r;
        }
      }
      _rooms = rooms;
      _motelNames = names;
      _depositPercents = percents;
    } catch (_) {
      // Không tải được phòng thì vẫn hiển thị hợp đồng, dùng "Phòng <id>" thay thế.
    }
  }

  String _roomLabel(int roomId) {
    final r = _rooms[roomId];
    return r != null ? 'P.${r.roomNumber}' : 'Phòng $roomId';
  }

  static String _percentText(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  static const _contractStatusText = {
    'ACTIVE': 'Đang hiệu lực',
    'DRAFT': 'Bản nháp',
    'PENDING_LIQUIDATION': 'Chờ thanh lý',
    'LIQUIDATED': 'Đã thanh lý',
    'CANCELED': 'Đã hủy',
    'CANCELLED': 'Đã hủy',
  };

  static const _depositStatusText = {
    'PENDING': 'Chưa thu',
    'UNPAID': 'Chưa thu',
    'PAID': 'Đã thu',
    'HOLDING': 'Đang giữ',
    'REFUNDED': 'Đã hoàn',
    'DEDUCTED': 'Đã khấu trừ',
  };

  /// Hợp đồng trong phạm vi màn hình (toàn bộ, hoặc chỉ của một phòng khi mở từ chi tiết phòng).
  List<ContractResult> get _scopedContracts =>
      widget.roomId == null ? _contracts : _contracts.where((c) => c.roomId == widget.roomId).toList();

  String _errMsg(Object e) => e.toString().replaceFirst('Exception: ', '');
  String _contractStatusLabel(String s) => _contractStatusText[s] ?? s;
  String _depositStatusLabel(String s) => _depositStatusText[s] ?? s;

  @override
  Widget build(BuildContext context) {
    final filtered = _scopedContracts.where((c) {
      if (widget.roomId != null && c.roomId != widget.roomId) return false;
      if (_selectedStatus != 'ALL') {
        if (_selectedStatus == 'ACTIVE' && c.status != 'ACTIVE') return false;
        if (_selectedStatus == 'DRAFT' && c.status != 'DRAFT') return false;
        if (_selectedStatus == 'LIQUIDATED' &&
            c.status != 'LIQUIDATED' &&
            c.status != 'CANCELED' &&
            c.status != 'CANCELLED') {
          return false;
        }
      }
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final code = (c.contractCode ?? '#${c.id}').toLowerCase();
        final room = _roomLabel(c.roomId).toLowerCase();
        return code.contains(q) || room.contains(q);
      }
      return true;
    }).toList();

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: widget.roomId == null
          ? null
          : AppBar(
              title: Text('Hợp đồng ${widget.roomLabel ?? _roomLabel(widget.roomId!)}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              backgroundColor: Colors.white,
              foregroundColor: const Color(0xFF1E293B),
              elevation: 0,
            ),
      floatingActionButton: FloatingActionButton(
        onPressed: _showCreateContractSheet,
        backgroundColor: AppColors.primary,
        elevation: 2,
        child: const Icon(Icons.add_rounded, color: Colors.white),
      ),
      body: Column(
        children: [
          // Search box
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: TextField(
              onChanged: (val) => setState(() => _searchQuery = val),
              decoration: InputDecoration(
                hintText: 'Tìm theo mã HĐ hoặc số phòng...',
                hintStyle: const TextStyle(color: AppColors.textSecondaryLight, fontSize: 13),
                prefixIcon: const Icon(Icons.search_rounded, size: 18, color: AppColors.textSecondaryLight),
                filled: true,
                fillColor: Colors.white,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.primary, width: 1.5)),
              ),
            ),
          ),

          // Filter Chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Row(
              children: [
                _filterChip('Tất cả (${_scopedContracts.length})', 'ALL'),
                _filterChip('Hiệu lực (${_scopedContracts.where((c) => c.status == 'ACTIVE').length})', 'ACTIVE'),
                _filterChip('Bản nháp (${_scopedContracts.where((c) => c.status == 'DRAFT').length})', 'DRAFT'),
                _filterChip('Đã thanh lý (${_scopedContracts.where((c) => c.status == 'LIQUIDATED' || c.status == 'CANCELED' || c.status == 'CANCELLED').length})', 'LIQUIDATED'),
              ],
            ),
          ),

          // Contracts list
          Expanded(
            child: RefreshIndicator(
              onRefresh: _loadContracts,
              color: AppColors.primary,
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator(color: AppColors.primary, strokeWidth: 2))
                  : filtered.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 70, height: 70,
                                decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: 0.08), shape: BoxShape.circle),
                                child: const Icon(Icons.description_outlined, size: 36, color: AppColors.primary),
                              ),
                              const SizedBox(height: 16),
                              const Text('Chưa có hợp đồng nào', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF1E293B))),
                              const SizedBox(height: 6),
                              const Text('Nhấn nút + bên dưới để tạo hợp đồng thuê phòng', style: TextStyle(fontSize: 12, color: AppColors.textSecondaryLight)),
                            ],
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
                          itemCount: filtered.length,
                          itemBuilder: (context, index) => _buildContractCard(filtered[index]),
                        ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _filterChip(String label, String value) {
    final isSelected = _selectedStatus == value;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: GestureDetector(
        onTap: () => setState(() => _selectedStatus = value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: isSelected ? AppColors.primary : Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: isSelected ? AppColors.primary : const Color(0xFFE2E8F0)),
            boxShadow: isSelected ? [BoxShadow(color: AppColors.primary.withValues(alpha: 0.25), blurRadius: 8, offset: const Offset(0, 3))] : [],
          ),
          child: Text(
            label,
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: isSelected ? Colors.white : AppColors.textSecondaryLight),
          ),
        ),
      ),
    );
  }

  Widget _buildContractCard(ContractResult c) {
    Color statusColor;
    String statusText;

    if (c.status == 'ACTIVE') {
      statusColor = AppColors.success;
      statusText = 'Hiệu lực';
    } else if (c.status == 'DRAFT') {
      statusColor = AppColors.warning;
      statusText = 'Bản nháp';
    } else {
      statusColor = Colors.grey;
      statusText = _contractStatusLabel(c.status);
    }

    final rentStr = c.rentPrice.toStringAsFixed(0).replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (m) => '${m[1]}.');
    final depositStr = c.depositAmount.toStringAsFixed(0).replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (m) => '${m[1]}.');

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFF1F5F9)),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 8, offset: const Offset(0, 3)),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => _showContractDetailSheet(c),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 40, height: 40,
                          decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
                          child: const Icon(Icons.description_outlined, color: AppColors.primary, size: 20),
                        ),
                        const SizedBox(width: 12),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(_roomLabel(c.roomId), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Color(0xFF1E293B))),
                            Text('Mã HĐ: ${c.contractCode ?? '#${c.id}'}', style: const TextStyle(fontSize: 12, color: AppColors.textSecondaryLight)),
                          ],
                        ),
                      ],
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(color: statusColor.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)),
                      child: Text(statusText, style: TextStyle(color: statusColor, fontSize: 11, fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(height: 1, color: const Color(0xFFF1F5F9)),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Giá thuê: ${rentStr}đ/tháng', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF1E293B))),
                    Text('Cọc: ${depositStr}đ (${_depositStatusLabel(c.depositStatus)})', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.primary)),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Thời hạn: ${c.startDate} ➔ ${c.endDate}', style: const TextStyle(fontSize: 11, color: AppColors.textSecondaryLight)),
                    const Row(
                      children: [
                        Text('Chi tiết', style: TextStyle(fontSize: 12, color: AppColors.primary, fontWeight: FontWeight.bold)),
                        SizedBox(width: 2),
                        Icon(Icons.arrow_forward_ios_rounded, size: 10, color: AppColors.primary),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ============ CHI TIẾT HỢP ĐỒNG (DETAIL + GIA HẠN + PHỤ LỤC + QUẢN LÝ CỌC + HỦY) ============
  void _showContractDetailSheet(ContractResult c) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDetailState) {
          final rentStr = c.rentPrice.toStringAsFixed(0).replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (m) => '${m[1]}.');
          final depositStr = c.depositAmount.toStringAsFixed(0).replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (m) => '${m[1]}.');
          final isDepositUnpaid = c.depositStatus == 'PENDING' || c.depositStatus == 'UNPAID';

          return Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
            ),
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40, height: 4,
                      decoration: BoxDecoration(color: const Color(0xFFE2E8F0), borderRadius: BorderRadius.circular(2)),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_roomLabel(c.roomId), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Color(0xFF1E293B))),
                          Text('Mã HĐ: ${c.contractCode ?? '#${c.id}'}', style: const TextStyle(fontSize: 13, color: AppColors.textSecondaryLight)),
                        ],
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)),
                        child: Text(_contractStatusLabel(c.status), style: const TextStyle(color: AppColors.primary, fontSize: 11, fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  if (isDepositUnpaid)
                    Container(
                      margin: const EdgeInsets.only(bottom: 16),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.amber.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.amber.withValues(alpha: 0.3)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.info_outline_rounded, color: Colors.amber, size: 22),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Chưa thu tiền đặt cọc', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF92400E))),
                                Text('Số tiền cọc cần thu: $depositStrđ', style: const TextStyle(fontSize: 11, color: Color(0xFF92400E))),
                              ],
                            ),
                          ),
                          ElevatedButton(
                            onPressed: () async {
                              Navigator.pop(ctx);
                              try {
                                await ContractService.collectDeposit(c.id);
                                _loadContracts();
                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Đã xác nhận thu tiền cọc!')));
                                }
                              } catch (e) {
                                if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Lỗi: ${_errMsg(e)}')));
                              }
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.amber[800],
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              elevation: 0,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                            child: const Text('Thu cọc', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                          ),
                        ],
                      ),
                    ),

                  // Contract Info items
                  Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        _detailRow('Thời hạn hợp đồng', '${c.startDate} ➔ ${c.endDate}'),
                        const Divider(height: 16),
                        _detailRow('Giá thuê hàng tháng', '$rentStrđ / tháng'),
                        const Divider(height: 16),
                        _detailRow('Tiền đặt cọc', '$depositStrđ (${_depositStatusLabel(c.depositStatus)})'),
                        const Divider(height: 16),
                        _detailRow('Ngày tính phí', c.billingDate ?? 'Đầu tháng'),
                        const Divider(height: 16),
                        _detailRow('Kỳ đóng tiền', '${c.paymentCycleMonths ?? 1} tháng / lần'),
                        if (c.intendedMoveOutDate != null) ...[
                          const Divider(height: 16),
                          _detailRow('Ngày báo chuyển đi', c.intendedMoveOutDate!),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Action Buttons row matching Web Frontend
                  const Text('Thao tác hợp đồng', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF1E293B))),
                  const SizedBox(height: 10),

                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            Navigator.pop(ctx);
                            _showRenewContractSheet(c);
                          },
                          icon: const Icon(Icons.autorenew_rounded, size: 16),
                          label: const Text('Gia hạn', style: TextStyle(fontSize: 12)),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.amber[800],
                            side: BorderSide(color: Colors.amber.withValues(alpha: 0.5)),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            Navigator.pop(ctx);
                            _showAppendixSheet(c);
                          },
                          icon: const Icon(Icons.post_add_rounded, size: 16),
                          label: const Text('Phụ lục', style: TextStyle(fontSize: 12)),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.primary,
                            side: BorderSide(color: AppColors.primary.withValues(alpha: 0.5)),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  if (c.status == 'LIQUIDATED' || c.status == 'CANCELED' || c.status == 'CANCELLED')
                    Text(
                      'Hợp đồng đã kết thúc, không còn thao tác nào.',
                      style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                    )
                  else if (c.status != 'DRAFT' && isDepositUnpaid)
                    Text(
                      'Cần thu đủ tiền cọc trước khi thanh lý hợp đồng.',
                      style: TextStyle(fontSize: 12, color: Colors.amber[800]),
                    )
                  else
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        if (c.status == 'DRAFT') {
                          _cancelContract(c);
                        } else {
                          _showSettlementSheet(c);
                        }
                      },
                      icon: Icon(c.status == 'DRAFT' ? Icons.cancel_outlined : Icons.logout_rounded, size: 16),
                      label: Text(c.status == 'DRAFT' ? 'Hủy hợp đồng nháp' : 'Thanh lý hợp đồng', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.danger,
                        side: BorderSide(color: AppColors.danger.withValues(alpha: 0.5)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _detailRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: const TextStyle(fontSize: 12, color: AppColors.textSecondaryLight)),
        Text(value, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF1E293B))),
      ],
    );
  }

  // ============ GIA HẠN HỢP ĐỒNG (RENEW FORM) ============
  void _showRenewContractSheet(ContractResult c) {
    final endDateCtrl = TextEditingController(
      text: DateTime.parse(c.endDate).add(const Duration(days: 365)).toIso8601String().substring(0, 10),
    );

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40, height: 4,
                  decoration: BoxDecoration(color: const Color(0xFFE2E8F0), borderRadius: BorderRadius.circular(2)),
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Icon(Icons.autorenew_rounded, color: Colors.amber[800], size: 24),
                  const SizedBox(width: 10),
                  const Text('Gia Hạn Hợp Đồng', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Color(0xFF1E293B))),
                ],
              ),
              const SizedBox(height: 16),
              Text('Hợp đồng hiện tại kết thúc vào: ${c.endDate}', style: const TextStyle(fontSize: 12, color: AppColors.textSecondaryLight)),
              const SizedBox(height: 14),
              _buildField('Ngày kết thúc mới (YYYY-MM-DD) *', endDateCtrl, '2027-10-01', Icons.event_outlined),
              const SizedBox(height: 24),

              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () async {
                    if (endDateCtrl.text.trim().isEmpty) return;
                    Navigator.pop(ctx);
                    try {
                      await ContractService.addAppendix(c.id, {
                        'type': 'RENEW',
                        'newEndDate': endDateCtrl.text.trim(),
                      });
                      _loadContracts();
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Đã gia hạn hợp đồng thành công!')));
                      }
                    } catch (e) {
                      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Lỗi gia hạn: $e')));
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: const Text('Xác nhận gia hạn', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ============ PHỤ LỤC HỢP ĐỒNG (APPENDIX FORM) ============
  void _showAppendixSheet(ContractResult c) {
    String appendixType = 'PRICE_CHANGE';
    final effectiveDateCtrl = TextEditingController(text: DateTime.now().toIso8601String().substring(0, 10));
    final newPriceCtrl = TextEditingController(text: c.rentPrice.toStringAsFixed(0));
    final newEndDateCtrl = TextEditingController();
    final moveOutCtrl = TextEditingController();
    final notesCtrl = TextEditingController();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
            ),
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40, height: 4,
                      decoration: BoxDecoration(color: const Color(0xFFE2E8F0), borderRadius: BorderRadius.circular(2)),
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Row(
                    children: [
                      Icon(Icons.post_add_rounded, color: AppColors.primary, size: 24),
                      SizedBox(width: 10),
                      Text('Tạo Phụ Lục Hợp Đồng', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Color(0xFF1E293B))),
                    ],
                  ),
                  const SizedBox(height: 18),

                  const Text('Loại điều chỉnh *', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF374151))),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<String>(
                    value: appendixType,
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: const Color(0xFFF8FAFC),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'PRICE_CHANGE', child: Text('Thay đổi giá thuê')),
                      DropdownMenuItem(value: 'RENEW', child: Text('Gia hạn hợp đồng')),
                      DropdownMenuItem(value: 'MOVE_OUT_NOTICE', child: Text('Báo ngày chuyển đi')),
                      DropdownMenuItem(value: 'MANUAL_CLAUSE', child: Text('Điều khoản phụ khác')),
                    ],
                    onChanged: (val) {
                      if (val != null) setSheetState(() => appendixType = val);
                    },
                  ),
                  const SizedBox(height: 14),

                  _buildField('Ngày hiệu lực (YYYY-MM-DD)', effectiveDateCtrl, '2026-10-01', Icons.calendar_today_outlined),
                  const SizedBox(height: 14),

                  if (appendixType == 'PRICE_CHANGE') ...[
                    _buildField('Giá thuê mới (đ/tháng) *', newPriceCtrl, '4000000', Icons.payments_outlined, inputType: TextInputType.number),
                    const SizedBox(height: 14),
                  ],

                  if (appendixType == 'RENEW') ...[
                    _buildField('Ngày kết thúc mới (YYYY-MM-DD) *', newEndDateCtrl, '2027-10-01', Icons.event_outlined),
                    const SizedBox(height: 14),
                  ],

                  if (appendixType == 'MOVE_OUT_NOTICE') ...[
                    _buildField('Ngày dự kiến dời đi *', moveOutCtrl, '2026-11-30', Icons.exit_to_app_outlined),
                    const SizedBox(height: 14),
                  ],

                  _buildField('Nội dung ghi chú điều khoản', notesCtrl, 'Ví dụ: Điều chỉnh theo thỏa thuận hai bên...', Icons.note_outlined),
                  const SizedBox(height: 24),

                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () async {
                        Navigator.pop(ctx);
                        try {
                          await ContractService.addAppendix(c.id, {
                            'type': appendixType,
                            if (effectiveDateCtrl.text.isNotEmpty) 'effectiveDate': effectiveDateCtrl.text.trim(),
                            if (appendixType == 'PRICE_CHANGE') 'newRentPrice': double.tryParse(newPriceCtrl.text),
                            if (appendixType == 'RENEW') 'newEndDate': newEndDateCtrl.text.trim(),
                            if (appendixType == 'MOVE_OUT_NOTICE') 'intendedMoveOutDate': moveOutCtrl.text.trim(),
                            if (notesCtrl.text.isNotEmpty) 'metadata': notesCtrl.text.trim(),
                          });
                          _loadContracts();
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Đã lưu phụ lục hợp đồng!')));
                          }
                        } catch (e) {
                          if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Lỗi: ${_errMsg(e)}')));
                        }
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      child: const Text('Lưu Phụ Lục', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ============ THANH LÝ HỢP ĐỒNG (TÍNH QUYẾT TOÁN -> XÁC NHẬN) ============
  // Giống luồng trên web: bước 1 nhập ngày dọn đi, chỉ số cuối, đền bù hư hại;
  // bước 2 xem kết quả quyết toán rồi mới xác nhận thanh lý.
  // Hợp đồng "Chờ thanh lý" đã xuất hóa đơn tất toán thì hiện đúng hóa đơn đó, không tính lại:
  // tính lại sẽ cộng chính hóa đơn tất toán vào nợ cũ và ra sai số tiền.
  void _showSettlementSheet(ContractResult c) {
    final moveOutCtrl =
        TextEditingController(text: c.intendedMoveOutDate ?? DateTime.now().toIso8601String().substring(0, 10));
    final electricCtrl = TextEditingController();
    final waterCtrl = TextEditingController();
    final damages = <DamageItemInput>[];
    final damageNameCtrls = <TextEditingController>[];
    final damageFeeCtrls = <TextEditingController>[];

    int step = 1;
    bool loading = false;
    bool checkedExisting = c.status != 'PENDING_LIQUIDATION';
    bool checkingExisting = false;
    String? error;
    SettlementCalcResult? result;

    String money(double v) => '${v.abs().toStringAsFixed(0).replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (m) => '${m[1]}.')}đ';

    List<DamageItemInput> collectDamages() {
      final list = <DamageItemInput>[];
      for (var i = 0; i < damages.length; i++) {
        final name = damageNameCtrls[i].text.trim();
        if (name.isEmpty) continue;
        list.add(DamageItemInput(
          itemName: name,
          penaltyFee: double.tryParse(damageFeeCtrls[i].text.replaceAll('.', '').trim()) ?? 0,
        ));
      }
      return list;
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          Future<void> loadExisting() async {
            checkingExisting = true;
            try {
              final existing = await ContractService.getSettlement(c.id);
              if (!ctx.mounted) return;
              setSheetState(() {
                checkingExisting = false;
                checkedExisting = true;
                result = existing;
                if (existing != null) step = 2;
              });
            } catch (e) {
              if (!ctx.mounted) return;
              setSheetState(() { checkingExisting = false; error = _errMsg(e); });
            }
          }

          if (!checkedExisting && !checkingExisting && error == null) loadExisting();

          Future<void> calculate() async {
            setSheetState(() { loading = true; error = null; });
            try {
              final r = await ContractService.calculateSettlement(
                contractId: c.id,
                moveOutDate: moveOutCtrl.text.trim(),
                finalElectricReading: double.tryParse(electricCtrl.text.trim()),
                finalWaterReading: double.tryParse(waterCtrl.text.trim()),
                damages: collectDamages(),
              );
              setSheetState(() { result = r; step = 2; loading = false; });
            } catch (e) {
              setSheetState(() { error = e.toString().replaceFirst('Exception: ', ''); loading = false; });
            }
          }

          Future<void> confirm() async {
            setSheetState(() { loading = true; error = null; });
            try {
              final done = await ContractService.confirmSettlement(
                contractId: c.id,
                moveOutDate: moveOutCtrl.text.trim(),
                finalElectricReading: double.tryParse(electricCtrl.text.trim()),
                finalWaterReading: double.tryParse(waterCtrl.text.trim()),
                damages: collectDamages(),
              );
              if (ctx.mounted) Navigator.pop(ctx);
              _loadContracts();
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(done.awaitingPayment
                        ? 'Đã tạo hóa đơn tất toán. Khách cần đóng thêm ${money(done.remainingAmount)}, thu đủ thì hợp đồng mới được thanh lý.'
                        : done.refundAmount > 0
                            ? 'Đã thanh lý hợp đồng. Hoàn lại khách ${money(done.refundAmount)} tiền cọc.'
                            : 'Đã thanh lý hợp đồng thành công!'),
                    backgroundColor: done.awaitingPayment ? AppColors.warning : AppColors.success,
                  ),
                );
              }
            } catch (e) {
              setSheetState(() { error = e.toString().replaceFirst('Exception: ', ''); loading = false; });
            }
          }

          Widget resultRow(String label, double v, {Color? color}) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(child: Text(label, style: const TextStyle(fontSize: 13, color: AppColors.textSecondaryLight))),
                    const SizedBox(width: 12),
                    Text('${v < 0 ? '-' : ''}${money(v)}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: color ?? const Color(0xFF1E293B))),
                  ],
                ),
              );

          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
            child: Container(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.9),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              ),
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40, height: 4,
                        decoration: BoxDecoration(color: const Color(0xFFE2E8F0), borderRadius: BorderRadius.circular(2)),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        const Icon(Icons.logout_rounded, color: AppColors.danger, size: 24),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text('Thanh lý hợp đồng ${_roomLabel(c.roomId)}',
                              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Color(0xFF1E293B))),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (error != null)
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.danger.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.danger.withValues(alpha: 0.25)),
                        ),
                        child: Text(error!, style: const TextStyle(fontSize: 12, color: AppColors.danger)),
                      ),
                    if (!checkedExisting)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Center(
                          child: checkingExisting
                              ? const CircularProgressIndicator(strokeWidth: 2)
                              : TextButton(onPressed: () => setSheetState(() => error = null), child: const Text('Thử lại')),
                        ),
                      )
                    else if (step == 1) ...[
                      _buildField('Ngày chuyển đi *', moveOutCtrl, '2026-12-31', Icons.event_outlined),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(child: _buildField('Số điện cuối', electricCtrl, 'Tùy chọn', Icons.bolt_outlined, inputType: const TextInputType.numberWithOptions(decimal: true))),
                          const SizedBox(width: 12),
                          Expanded(child: _buildField('Số nước cuối', waterCtrl, 'Tùy chọn', Icons.water_drop_outlined, inputType: const TextInputType.numberWithOptions(decimal: true))),
                        ],
                      ),
                      const SizedBox(height: 18),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Tài sản hư hại / đền bù', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF1E293B))),
                          TextButton.icon(
                            onPressed: () => setSheetState(() {
                              damages.add(DamageItemInput());
                              damageNameCtrls.add(TextEditingController());
                              damageFeeCtrls.add(TextEditingController());
                            }),
                            icon: const Icon(Icons.add_rounded, size: 16),
                            label: const Text('Thêm', style: TextStyle(fontSize: 12)),
                          ),
                        ],
                      ),
                      if (damages.isEmpty)
                        const Text('Chưa ghi nhận tài sản hư hại nào.', style: TextStyle(fontSize: 12, color: AppColors.textSecondaryLight)),
                      for (var i = 0; i < damages.length; i++)
                        Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Expanded(flex: 3, child: _buildField('Tên tài sản / lỗi', damageNameCtrls[i], 'Hỏng khóa cửa', Icons.build_outlined)),
                              const SizedBox(width: 8),
                              Expanded(flex: 2, child: _buildField('Khấu trừ (đ)', damageFeeCtrls[i], '0', Icons.payments_outlined, inputType: TextInputType.number)),
                              IconButton(
                                onPressed: () => setSheetState(() {
                                  damages.removeAt(i);
                                  damageNameCtrls.removeAt(i).dispose();
                                  damageFeeCtrls.removeAt(i).dispose();
                                }),
                                icon: const Icon(Icons.delete_outline_rounded, color: AppColors.danger, size: 20),
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: TextButton(
                              onPressed: loading ? null : () => Navigator.pop(ctx),
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: Color(0xFFE2E8F0))),
                              ),
                              child: const Text('Hủy', style: TextStyle(color: AppColors.textSecondaryLight, fontWeight: FontWeight.w600)),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 2,
                            child: ElevatedButton(
                              onPressed: loading ? null : calculate,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primary,
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                elevation: 0,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              ),
                              child: Text(loading ? 'Đang tính...' : 'Tính toán thanh lý',
                                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14)),
                            ),
                          ),
                        ],
                      ),
                    ] else if (result!.settlementInvoiceId != null) ...[
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: AppColors.primary.withValues(alpha: 0.15)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Hóa đơn tất toán #${result!.settlementInvoiceId}',
                                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
                            const SizedBox(height: 8),
                            for (final line in result!.details) resultRow(line.description, line.amount),
                            const Divider(height: 20),
                            resultRow('Tổng tiền hóa đơn', result!.totalAmount),
                            resultRow('Khấu trừ tiền cọc', -result!.balanceDeduction, color: AppColors.success),
                            if (result!.remainingAmount > 0)
                              resultRow('Khách cần đóng thêm', result!.remainingAmount, color: AppColors.danger)
                            else
                              const Padding(
                                padding: EdgeInsets.only(top: 4),
                                child: Text('Hóa đơn đã thu đủ.',
                                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.success)),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        result!.remainingAmount > 0
                            ? 'Hãy thu đủ hóa đơn này ở mục Hóa đơn. Thu đủ thì hợp đồng tự được thanh lý.'
                            : 'Bạn có thể xác nhận để hoàn tất thanh lý hợp đồng.',
                        style: const TextStyle(fontSize: 12, color: AppColors.textSecondaryLight),
                      ),
                      const SizedBox(height: 18),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          onPressed: loading ? null : (result!.remainingAmount > 0 ? () => Navigator.pop(ctx) : confirm),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: result!.remainingAmount > 0 ? AppColors.primary : AppColors.success,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            elevation: 0,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          child: Text(
                              loading
                                  ? 'Đang xử lý...'
                                  : result!.remainingAmount > 0
                                      ? 'Đóng'
                                      : 'Xác nhận hoàn tất tất toán',
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14)),
                        ),
                      ),
                    ] else ...[
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: AppColors.primary.withValues(alpha: 0.15)),
                        ),
                        child: Column(
                          children: [
                            resultRow('Tiền cọc ban đầu', result!.deposit),
                            resultRow('Nợ hóa đơn chưa đóng', result!.currentDebt, color: AppColors.danger),
                            resultRow('Tiền phòng theo ngày', result!.proRatedRent),
                            resultRow('Tiền điện nước cuối kỳ', result!.finalUtilities),
                            resultRow('Chi phí khấu trừ tài sản', result!.repairFees, color: AppColors.danger),
                            const Divider(height: 20),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  result!.netAmount >= 0 ? 'Khách nhận lại' : 'Khách đóng thêm',
                                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                                ),
                                Text(
                                  money(result!.netAmount),
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                    color: result!.netAmount >= 0 ? AppColors.success : AppColors.danger,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Expanded(
                            child: TextButton(
                              onPressed: loading ? null : () => setSheetState(() { step = 1; error = null; }),
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: Color(0xFFE2E8F0))),
                              ),
                              child: const Text('Quay lại', style: TextStyle(color: AppColors.textSecondaryLight, fontWeight: FontWeight.w600)),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 2,
                            child: ElevatedButton(
                              onPressed: loading ? null : confirm,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.danger,
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                elevation: 0,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              ),
                              child: Text(loading ? 'Đang xử lý...' : 'Xác nhận thanh lý',
                                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14)),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  // ============ HỦY HỢP ĐỒNG (CANCEL) ============
  void _cancelContract(ContractResult c) async {
    final reasonCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hủy hợp đồng'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Bạn có chắc muốn hủy hợp đồng ${c.contractCode ?? '#${c.id}'}? Phòng sẽ được giải phóng trạng thái.'),
            const SizedBox(height: 12),
            TextField(controller: reasonCtrl, decoration: const InputDecoration(labelText: 'Lý do hủy (tùy chọn)', border: OutlineInputBorder())),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Đóng')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Xác nhận hủy', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        await ContractService.cancel(c.id, reason: reasonCtrl.text.trim());
        _loadContracts();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Đã hủy hợp đồng!')));
        }
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Lỗi: ${_errMsg(e)}')));
      }
    }
  }

  // ============ TẠO HỢP ĐỒNG MỚI (CREATE CONTRACT MODAL) ============
  void _showCreateContractSheet() async {
    List<ResidentResult> residents = [];
    try {
      final residentRes = await ResidentService.list();
      residents = residentRes.content;
    } catch (_) {}
    await _loadRooms();

    if (!mounted) return;

    // Backend chỉ cho tạo hợp đồng với phòng đang TRỐNG hoặc ĐÃ ĐẶT CỌC.
    final availableRooms = _rooms.values
        .where((r) => r.status == 'EMPTY' || r.status == 'DEPOSITED')
        .toList()
      ..sort((a, b) {
        final byMotel = (_motelNames[a.motelId] ?? '').compareTo(_motelNames[b.motelId] ?? '');
        return byMotel != 0 ? byMotel : a.roomNumber.compareTo(b.roomNumber);
      });
    RoomResult? selectedRoom;
    final rentPriceCtrl = TextEditingController();
    final depositCtrl = TextEditingController();
    final startCtrl = TextEditingController(text: DateTime.now().toIso8601String().substring(0, 10));
    final endCtrl = TextEditingController(text: DateTime.now().add(const Duration(days: 365)).toIso8601String().substring(0, 10));
    final phoneCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final idCardCtrl = TextEditingController();
    final emailCtrl = TextEditingController();

    // Dịch vụ đi kèm: serviceId -> số lượng. Phải gửi lên khi tạo, vì lúc thu cọc backend hủy
    // mọi dịch vụ đang gán cho phòng mà không có trong hợp đồng.
    List<ServiceResult> services = [];
    final serviceQty = <int, int>{};
    bool servicesReady = false;
    String? servicesError;

    String repType = 'new'; // 'existing' | 'new'
    ResidentResult? selectedResident = residents.isNotEmpty ? residents.first : null;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setCreateState) {
          Future<void> loadServices(RoomResult room) async {
            setCreateState(() {
              services = [];
              serviceQty.clear();
              servicesReady = false;
              servicesError = null;
            });
            try {
              final all = await ServiceService.list(room.motelId);
              final assigned = (await ServiceService.listByRoom(room.motelId, room.id)).map((s) => s.id).toSet();
              if (!ctx.mounted || selectedRoom?.id != room.id) return;
              setCreateState(() {
                services = all;
                for (final s in all) {
                  if (s.mandatory || assigned.contains(s.id)) serviceQty[s.id] = 1;
                }
                servicesReady = true;
              });
            } catch (e) {
              if (!ctx.mounted || selectedRoom?.id != room.id) return;
              setCreateState(() => servicesError = _errMsg(e));
            }
          }

          return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
            ),
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40, height: 4,
                      decoration: BoxDecoration(color: const Color(0xFFE2E8F0), borderRadius: BorderRadius.circular(2)),
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Row(
                    children: [
                      Icon(Icons.note_add_rounded, color: AppColors.primary, size: 24),
                      SizedBox(width: 10),
                      Text('Lập Hợp Đồng Thuê Phòng', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Color(0xFF1E293B))),
                    ],
                  ),
                  const SizedBox(height: 18),

                  const Text('Phòng *', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF374151))),
                  const SizedBox(height: 6),
                  if (availableRooms.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.amber.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.amber.withValues(alpha: 0.3)),
                      ),
                      child: const Text(
                        'Không có phòng nào đang trống hoặc đã đặt cọc để lập hợp đồng.',
                        style: TextStyle(fontSize: 12, color: Color(0xFF92400E)),
                      ),
                    )
                  else
                    DropdownButtonFormField<RoomResult>(
                      value: selectedRoom,
                      isExpanded: true,
                      hint: const Text('Chọn phòng', style: TextStyle(fontSize: 14)),
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.meeting_room_outlined, size: 18, color: AppColors.textSecondaryLight),
                        filled: true,
                        fillColor: const Color(0xFFF8FAFC),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
                        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
                      ),
                      items: availableRooms
                          .map((r) => DropdownMenuItem(
                                value: r,
                                child: Text(
                                  '${_motelNames[r.motelId] ?? 'Khu trọ'} - P.${r.roomNumber}${r.status == 'DEPOSITED' ? ' (đã cọc)' : ''}',
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 14),
                                ),
                              ))
                          .toList(),
                      onChanged: (val) {
                        setCreateState(() {
                          selectedRoom = val;
                          final price = val?.basePrice ?? 0;
                          rentPriceCtrl.text = price > 0 ? price.toStringAsFixed(0) : '';
                          depositCtrl.text = price > 0
                              ? ContractService.defaultDeposit(price, _depositPercents[val!.motelId]).toStringAsFixed(0)
                              : '';
                        });
                        if (val != null) loadServices(val);
                      },
                    ),
                  const SizedBox(height: 14),

                  // Tab chọn khách cũ hay tạo khách mới
                  Container(
                    decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.all(4),
                    child: Row(
                      children: [
                        Expanded(
                          child: GestureDetector(
                            onTap: () => setCreateState(() => repType = 'new'),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              decoration: BoxDecoration(
                                color: repType == 'new' ? Colors.white : Colors.transparent,
                                borderRadius: BorderRadius.circular(8),
                                boxShadow: repType == 'new' ? [const BoxShadow(color: Colors.black12, blurRadius: 4)] : [],
                              ),
                              alignment: Alignment.center,
                              child: Text('Khách thuê mới', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: repType == 'new' ? AppColors.primary : AppColors.textSecondaryLight)),
                            ),
                          ),
                        ),
                        if (residents.isNotEmpty)
                          Expanded(
                            child: GestureDetector(
                              onTap: () => setCreateState(() => repType = 'existing'),
                              child: Container(
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                decoration: BoxDecoration(
                                  color: repType == 'existing' ? Colors.white : Colors.transparent,
                                  borderRadius: BorderRadius.circular(8),
                                  boxShadow: repType == 'existing' ? [const BoxShadow(color: Colors.black12, blurRadius: 4)] : [],
                                ),
                                alignment: Alignment.center,
                                child: Text('Khách đã có sẵn', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: repType == 'existing' ? AppColors.primary : AppColors.textSecondaryLight)),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  if (repType == 'existing' && residents.isNotEmpty) ...[
                    DropdownButtonFormField<ResidentResult>(
                      value: selectedResident,
                      decoration: InputDecoration(
                        labelText: 'Chọn khách thuê đại diện',
                        filled: true,
                        fillColor: const Color(0xFFF8FAFC),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      items: residents.map((r) => DropdownMenuItem(value: r, child: Text('${r.fullName} - ${r.phone}'))).toList(),
                      onChanged: (val) => setCreateState(() => selectedResident = val),
                    ),
                    const SizedBox(height: 14),
                  ] else ...[
                    _buildField('Họ tên khách thuê chính *', nameCtrl, 'Nguyễn Văn A', Icons.person_outline),
                    const SizedBox(height: 14),
                    _buildField('Số điện thoại *', phoneCtrl, '0901234567', Icons.phone_outlined, inputType: TextInputType.phone),
                    const SizedBox(height: 14),
                    _buildField('Số CCCD/CMND *', idCardCtrl, '079090000000', Icons.badge_outlined, inputType: TextInputType.number),
                    const SizedBox(height: 14),
                    _buildField('Email (không bắt buộc)', emailCtrl, 'email@example.com', Icons.email_outlined, inputType: TextInputType.emailAddress),
                    const SizedBox(height: 14),
                  ],

                  Row(
                    children: [
                      Expanded(child: _buildField('Giá thuê (đ/tháng) *', rentPriceCtrl, '3500000', Icons.payments_outlined, inputType: TextInputType.number)),
                      const SizedBox(width: 12),
                      Expanded(child: _buildField('Tiền cọc (đ) *', depositCtrl, '3500000', Icons.shield_outlined, inputType: TextInputType.number)),
                    ],
                  ),
                  if (selectedRoom != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Tiền cọc gợi ý bằng ${_percentText(_depositPercents[selectedRoom!.motelId] ?? 100)}% giá thuê, theo cài đặt của khu trọ.',
                      style: const TextStyle(fontSize: 11, color: AppColors.textSecondaryLight),
                    ),
                  ],
                  const SizedBox(height: 14),

                  Row(
                    children: [
                      Expanded(child: _buildField('Ngày bắt đầu', startCtrl, '2026-10-01', Icons.calendar_today_outlined)),
                      const SizedBox(width: 12),
                      Expanded(child: _buildField('Ngày kết thúc', endCtrl, '2027-10-01', Icons.event_outlined)),
                    ],
                  ),
                  if (selectedRoom != null) ...[
                    const SizedBox(height: 14),
                    const Text('Dịch vụ đi kèm', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF374151))),
                    if (servicesError != null)
                      Row(
                        children: [
                          Expanded(
                            child: Text('Không tải được dịch vụ: $servicesError', style: const TextStyle(fontSize: 12, color: AppColors.danger)),
                          ),
                          TextButton(onPressed: () => loadServices(selectedRoom!), child: const Text('Thử lại')),
                        ],
                      )
                    else if (!servicesReady)
                      const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: LinearProgressIndicator())
                    else if (services.isEmpty)
                      const Padding(
                        padding: EdgeInsets.only(top: 6),
                        child: Text('Khu trọ chưa có dịch vụ nào.', style: TextStyle(fontSize: 12, color: AppColors.textSecondaryLight)),
                      )
                    else
                      for (final s in services)
                        Row(
                          children: [
                            Expanded(
                              // Material riêng: nền trắng của sheet sẽ che hiệu ứng chạm của ListTile.
                              child: Material(
                              type: MaterialType.transparency,
                              child: CheckboxListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                controlAffinity: ListTileControlAffinity.leading,
                                title: Text(s.mandatory ? '${s.name} (bắt buộc)' : s.name, style: const TextStyle(fontSize: 13)),
                                value: serviceQty.containsKey(s.id),
                                onChanged: s.mandatory
                                    ? null
                                    : (on) => setCreateState(() => on == true ? serviceQty[s.id] = 1 : serviceQty.remove(s.id)),
                              ),
                              ),
                            ),
                            if (s.chargeType == 'PER_QUANTITY' && serviceQty.containsKey(s.id)) ...[
                              IconButton(
                                tooltip: 'Giảm số lượng ${s.name}',
                                icon: const Icon(Icons.remove_circle_outline, size: 20),
                                onPressed: serviceQty[s.id]! > 1 ? () => setCreateState(() => serviceQty[s.id] = serviceQty[s.id]! - 1) : null,
                              ),
                              Text('${serviceQty[s.id]}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                              IconButton(
                                tooltip: 'Tăng số lượng ${s.name}',
                                icon: const Icon(Icons.add_circle_outline, size: 20),
                                onPressed: () => setCreateState(() => serviceQty[s.id] = serviceQty[s.id]! + 1),
                              ),
                            ],
                          ],
                        ),
                  ],
                  const SizedBox(height: 24),

                  Row(
                    children: [
                      Expanded(
                        child: TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: Color(0xFFE2E8F0))),
                          ),
                          child: const Text('Hủy', style: TextStyle(color: AppColors.textSecondaryLight, fontWeight: FontWeight.w600)),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 2,
                        child: ElevatedButton(
                          onPressed: () async {
                            final rId = selectedRoom?.id;
                            final rent = double.tryParse(rentPriceCtrl.text);
                            final dep = double.tryParse(depositCtrl.text);

                            if (rId == null || rent == null || dep == null) {
                              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(rId == null ? 'Vui lòng chọn phòng!' : 'Vui lòng điền đủ các mục bắt buộc!')));
                              return;
                            }

                            if (!servicesReady) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Chưa tải xong dịch vụ của phòng, vui lòng thử lại!')),
                              );
                              return;
                            }

                            // Kiểm tra ngay trên form để người dùng không mất dữ liệu đã nhập.
                            final needNewGuest = !(repType == 'existing' && selectedResident != null);
                            if (needNewGuest &&
                                (nameCtrl.text.trim().isEmpty || phoneCtrl.text.trim().isEmpty || idCardCtrl.text.trim().isEmpty)) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Vui lòng nhập họ tên, số điện thoại và số CCCD của khách thuê!')),
                              );
                              return;
                            }
                            if (startCtrl.text.trim().isEmpty || endCtrl.text.trim().isEmpty) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Vui lòng nhập ngày bắt đầu và ngày kết thúc!')),
                              );
                              return;
                            }

                            Navigator.pop(ctx);
                            try {
                              final body = {
                                'roomId': rId,
                                'rentPrice': rent,
                                'depositAmount': dep,
                                'startDate': startCtrl.text.trim(),
                                'endDate': endCtrl.text.trim(),
                                'depositStatus': 'UNPAID',
                                'serviceItems': [
                                  for (final e in serviceQty.entries) {'serviceId': e.key, 'quantity': e.value},
                                ],
                              };

                              if (repType == 'existing' && selectedResident != null) {
                                body['primaryResidentUserId'] = selectedResident!.userId;
                              } else {
                                body['primaryResidentFullName'] = nameCtrl.text.trim();
                                body['primaryResidentPhone'] = phoneCtrl.text.trim();
                                body['primaryResidentIdCardNumber'] = idCardCtrl.text.trim();
                                if (emailCtrl.text.isNotEmpty) body['primaryResidentEmail'] = emailCtrl.text.trim();
                              }

                              await ContractService.create(body);
                              _loadContracts();
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: const Text('Đã tạo hợp đồng thành công!'),
                                    backgroundColor: AppColors.success,
                                    behavior: SnackBarBehavior.floating,
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                  ),
                                );
                              }
                            } catch (e) {
                              if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Lỗi tạo hợp đồng: ${_errMsg(e)}')));
                            }
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            elevation: 0,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          child: const Text('Tạo Hợp Đồng', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
        },
      ),
    );
  }

  Widget _buildField(String label, TextEditingController ctrl, String hint, IconData icon, {TextInputType inputType = TextInputType.text}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF374151))),
        const SizedBox(height: 6),
        TextField(
          controller: ctrl,
          keyboardType: inputType,
          style: const TextStyle(fontSize: 14),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: const TextStyle(color: AppColors.textSecondaryLight, fontSize: 14),
            prefixIcon: Icon(icon, size: 18, color: AppColors.textSecondaryLight),
            filled: true,
            fillColor: const Color(0xFFF8FAFC),
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.primary, width: 1.5)),
          ),
        ),
      ],
    );
  }
}
