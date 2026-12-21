import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/models/invoice_breakdown.dart';
import '../../../core/services/invoice_service.dart';
import 'viet_qr_payment_sheet.dart';

String _fmt(double v) => v.toStringAsFixed(0).replaceAllMapped(
      RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
      (m) => '${m[1]}.',
    );

String _fmtMonth(String? raw) {
  if (raw == null || raw.isEmpty) return '-';
  try {
    final d = DateTime.parse(raw);
    return 'Tháng ${d.month}/${d.year}';
  } catch (_) {
    return raw.length >= 7 ? raw.substring(0, 7) : raw;
  }
}

String _fmtDate(String? raw) {
  if (raw == null || raw.isEmpty) return 'Không có';
  try {
    final d = DateTime.parse(raw);
    return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
  } catch (_) {
    return raw;
  }
}

class InvoiceDetailSheet extends StatefulWidget {
  final int invoiceId;
  final InvoiceResult? initialInvoice;
  final VoidCallback? onPaymentSuccess;

  /// Thao tác của quản lý; để trống ở màn hình khách thuê.
  final ValueChanged<InvoiceResult>? onCollect;
  final ValueChanged<InvoiceResult>? onCancel;

  const InvoiceDetailSheet({
    super.key,
    required this.invoiceId,
    this.initialInvoice,
    this.onPaymentSuccess,
    this.onCollect,
    this.onCancel,
  });

  static void show(
    BuildContext context, {
    required int invoiceId,
    InvoiceResult? initialInvoice,
    VoidCallback? onPaymentSuccess,
    ValueChanged<InvoiceResult>? onCollect,
    ValueChanged<InvoiceResult>? onCancel,
  }) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => InvoiceDetailSheet(
        invoiceId: invoiceId,
        initialInvoice: initialInvoice,
        onPaymentSuccess: onPaymentSuccess,
        onCollect: onCollect,
        onCancel: onCancel,
      ),
    );
  }

  @override
  State<InvoiceDetailSheet> createState() => _InvoiceDetailSheetState();
}

class _InvoiceDetailSheetState extends State<InvoiceDetailSheet> {
  InvoiceResult? _invoice;
  bool _isLoading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _invoice = widget.initialInvoice;
    _fetchDetail();
  }

  Future<void> _fetchDetail() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final res = await InvoiceService.get(widget.invoiceId);
      if (mounted) {
        setState(() {
          _invoice = res;
          _isLoading = false;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString().replaceFirst('Exception: ', '');
          _isLoading = false;
        });
      }
    }
  }

  void _copySummary(List<InvoiceFeeLine> feeItems) {
    if (_invoice == null) return;
    final inv = _invoice!;
    final sb = StringBuffer();
    sb.writeln('=== THÔNG TIN HÓA ĐƠN #${inv.id} ===');
    sb.writeln('Phòng: ${inv.roomNumber != null ? 'P.${inv.roomNumber}' : 'P.${inv.roomId}'}');
    sb.writeln('Kỳ thanh toán: ${_fmtMonth(inv.billingMonth)}');
    sb.writeln('Hạn nộp: ${_fmtDate(inv.dueDate)}');
    sb.writeln('Trạng thái: ${_isVoid(inv) ? 'Đã hủy' : inv.status == 'PAID' ? 'Đã thanh toán' : inv.status == 'PARTIAL' ? 'Một phần' : 'Chưa thanh toán'}');
    sb.writeln('---------------------------');
    for (final d in feeItems) {
      sb.writeln('• ${d.name}: ${_fmt(d.amount)}đ');
    }
    sb.writeln('---------------------------');
    sb.writeln('Tổng cộng: ${_fmt(inv.totalAmount)}đ');
    if (inv.balanceDeduction > 0) sb.writeln('${inv.deductionLabel}: -${_fmt(inv.balanceDeduction)}đ');
    sb.writeln('Đã thu: ${_fmt(inv.paidAmount)}đ');
    if (!_isVoid(inv)) sb.writeln('${_remainingLabel(inv)}: ${_fmt(inv.remainingAmount.abs())}đ');

    Clipboard.setData(ClipboardData(text: sb.toString()));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Đã sao chép tóm tắt hóa đơn vào bộ nhớ tạm!'),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.92),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Handle bar
            const SizedBox(height: 12),
            Container(
              width: 44,
              height: 5,
              decoration: BoxDecoration(
                color: const Color(0xFFE2E8F0),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(height: 14),

            // Header Bar
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.receipt_long_rounded, color: AppColors.primary, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Chi tiết hóa đơn #${widget.invoiceId}',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Color(0xFF1E293B)),
                        ),
                        Text(
                          _invoice != null
                              ? '${_invoice!.roomNumber != null ? 'Phòng P.${_invoice!.roomNumber}' : 'Phòng ${_invoice!.roomId}'} · ${_fmtMonth(_invoice!.billingMonth)}'
                              : 'Đang tải thông tin...',
                          style: const TextStyle(fontSize: 11, color: AppColors.textSecondaryLight),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded, color: AppColors.textSecondaryLight),
                    splashRadius: 20,
                  ),
                ],
              ),
            ),
            const Divider(height: 20, thickness: 1, color: Color(0xFFF1F5F9)),

            // Content
            Flexible(
              child: _isLoading && _invoice == null
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 40),
                      child: Center(
                        child: CircularProgressIndicator(color: AppColors.primary, strokeWidth: 2.5),
                      ),
                    )
                  : _error != null && _invoice == null
                      ? Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            children: [
                              const Icon(Icons.error_outline_rounded, size: 40, color: AppColors.danger),
                              const SizedBox(height: 10),
                              Text('Lỗi: $_error', textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, color: AppColors.textSecondaryLight)),
                              const SizedBox(height: 16),
                              ElevatedButton(onPressed: _fetchDetail, child: const Text('Thử lại')),
                            ],
                          ),
                        )
                      : _invoice != null
                          ? SingleChildScrollView(
                              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                              child: _buildInvoiceContent(_invoice!),
                            )
                          : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }

  static bool _isVoid(InvoiceResult inv) => inv.status == 'VOID' || inv.status == 'CANCELLED';

  static String _remainingLabel(InvoiceResult inv) {
    if (inv.remainingAmount > 0) return inv.isSettlement ? 'Số tiền khách cần đóng' : 'Còn lại cần thanh toán';
    if (inv.remainingAmount < 0) return 'Số tiền hoàn lại khách';
    return 'Đã thanh toán đủ';
  }

  Widget _buildInvoiceContent(InvoiceResult inv) {
    final isPending = inv.isUnpaid;
    final isManager = widget.onCollect != null || widget.onCancel != null;
    final breakdown = InvoiceBreakdown.of(inv);
    final feeItems = breakdown.lines;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Room & Status Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        inv.roomNumber != null ? 'Phòng P.${inv.roomNumber}' : 'Phòng ${inv.roomId}',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: Color(0xFF1E293B)),
                      ),
                      const SizedBox(height: 2),
                      Text('Mã hóa đơn: #${inv.id}', style: const TextStyle(fontSize: 11, fontFamily: 'monospace', color: AppColors.textSecondaryLight)),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      _buildStatusBadge(inv.status),
                      const SizedBox(height: 6),
                      Text(
                        inv.isSettlement ? 'Hóa đơn tất toán' : 'Hóa đơn hàng tháng',
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.textSecondaryLight),
                      ),
                    ],
                  ),
                ],
              ),
              const Divider(height: 20, color: Color(0xFFE2E8F0)),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _metaInfo('Kỳ hóa đơn', _fmtMonth(inv.billingMonth)),
                  _metaInfo('Hạn thanh toán', _fmtDate(inv.dueDate)),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        // Section: Breakdown of fees (Chi tiết các khoản phí)
        const Text(
          'CHI TIẾT CÁC KHOẢN PHÍ',
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.textSecondaryLight, letterSpacing: 0.5),
        ),
        const SizedBox(height: 10),
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: feeItems.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(20),
                  child: Center(
                    child: _isLoading
                        ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                        : _error != null
                            ? TextButton(onPressed: _fetchDetail, child: Text('Không tải được chi tiết: $_error\nNhấn để thử lại', textAlign: TextAlign.center))
                            : const Text('Không có chi tiết các khoản phí', style: TextStyle(fontSize: 12, color: AppColors.textSecondaryLight)),
                  ),
                )
              : ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: feeItems.length,
                  separatorBuilder: (_, __) => const Divider(height: 1, color: Color(0xFFF1F5F9)),
                  itemBuilder: (_, i) => _buildFeeItem(feeItems[i]),
                ),
        ),
        const SizedBox(height: 18),

        // Section: Breakdown Table (Bảng kê chi tiết các khoản tiền đóng góp)
        const Text(
          'BẢNG KÊ CHI TIẾT CÁC KHOẢN TIỀN ĐÓNG GÓP',
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.textSecondaryLight, letterSpacing: 0.5),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Column(
            children: [
              for (final f in feeItems) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: Text(f.name, style: const TextStyle(fontSize: 13, color: Color(0xFF334155), fontWeight: FontWeight.w500))),
                      const SizedBox(width: 12),
                      Text('${_fmt(f.amount)}đ', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF1E293B), fontFamily: 'monospace')),
                    ],
                  ),
                ),
              ],
              const Divider(height: 18, color: Color(0xFFE2E8F0)),
              _summaryRow('Tổng cộng hóa đơn', '${_fmt(inv.totalAmount)}đ', bold: true, size: 13),
              if (inv.balanceDeduction > 0) ...[
                const SizedBox(height: 6),
                _summaryRow(inv.deductionLabel, '-${_fmt(inv.balanceDeduction)}đ', color: const Color(0xFF059669)),
              ],
              const SizedBox(height: 6),
              _summaryRow('Đã thanh toán', '${inv.paidAmount > 0 ? '-' : ''}${_fmt(inv.paidAmount)}đ', color: const Color(0xFF059669)),
              if (!_isVoid(inv)) ...[
                const Divider(height: 18, color: Color(0xFFE2E8F0)),
                _summaryRow(
                  _remainingLabel(inv),
                  '${_fmt(inv.remainingAmount.abs())}đ',
                  bold: true,
                  color: inv.remainingAmount > 0 ? AppColors.danger : const Color(0xFF059669),
                  size: 15,
                ),
              ],
              if (inv.status == 'PARTIAL') ...[
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: inv.paidRatio,
                    minHeight: 6,
                    backgroundColor: const Color(0xFFF1F5F9),
                    valueColor: const AlwaysStoppedAnimation(Color(0xFF059669)),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Tiến độ: ${(inv.paidRatio * 100).toStringAsFixed(1)}%',
                  style: const TextStyle(fontSize: 10, color: AppColors.textSecondaryLight),
                ),
              ],
            ],
          ),
        ),

        // Section: System Automatic Formulas if snapshot exists
        if (breakdown.formulas.isNotEmpty) ...[
          const SizedBox(height: 18),
          const Text(
            'CÔNG THỨC TÍNH CHI TIẾT (HỆ THỐNG TỰ ĐỘNG)',
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.textSecondaryLight, letterSpacing: 0.5),
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final formula in breakdown.formulas) _buildFormulaItem(formula),
              ],
            ),
          ),
        ],

        const SizedBox(height: 24),

        // Footer Actions
        if (isPending) ...[
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () {
                Navigator.pop(context);
                VietQrPaymentSheet.show(
                  context,
                  invoiceId: inv.id,
                  onSuccess: widget.onPaymentSuccess,
                );
              },
              icon: const Icon(Icons.qr_code_2_rounded, size: 20),
              label: Text(isManager ? 'Mã QR thanh toán' : 'Thanh toán bằng VietQR ➜', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF059669),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
          ),
          const SizedBox(height: 10),
          if (widget.onCollect != null) ...[
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () {
                  Navigator.pop(context);
                  widget.onCollect!(inv);
                },
                icon: const Icon(Icons.credit_card_rounded, size: 20),
                label: Text('Thu tiền ${_fmt(inv.debt)}đ', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF059669),
                  side: const BorderSide(color: Color(0xFF059669)),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
        ],

        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _copySummary(feeItems),
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text('Sao chép tóm tắt', style: TextStyle(fontSize: 12)),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  side: const BorderSide(color: Color(0xFFE2E8F0)),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.pop(context),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  side: const BorderSide(color: Color(0xFFE2E8F0)),
                ),
                child: const Text('Đóng', style: TextStyle(color: AppColors.textSecondaryLight, fontSize: 12)),
              ),
            ),
          ],
        ),
        if (widget.onCancel != null && !_isVoid(inv)) ...[
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            child: TextButton.icon(
              onPressed: () {
                Navigator.pop(context);
                widget.onCancel!(inv);
              },
              icon: const Icon(Icons.cancel_outlined, size: 18),
              label: const Text('Hủy hóa đơn', style: TextStyle(fontWeight: FontWeight.bold)),
              style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            ),
          ),
        ],
      ],
    );
  }

  Widget _metaInfo(String label, String value) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 11, color: AppColors.textSecondaryLight)),
          const SizedBox(height: 2),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: Color(0xFF1E293B))),
        ],
      );

  Widget _buildFeeItem(InvoiceFeeLine line) {
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  line.name,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Color(0xFF1E293B)),
                ),
                const SizedBox(height: 4),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    'Loại: ${line.typeLabel}',
                    style: const TextStyle(fontSize: 10, color: Color(0xFF475569), fontWeight: FontWeight.w600),
                  ),
                ),
                if (line.usage != null) ...[
                  const SizedBox(height: 5),
                  Text(
                    line.usage!,
                    style: const TextStyle(fontSize: 11, color: Color(0xFF0284C7), fontWeight: FontWeight.w600),
                  ),
                ],
                if (line.unitPrice != null) ...[
                  const SizedBox(height: 2),
                  Text(line.unitPrice!, style: const TextStyle(fontSize: 11, color: AppColors.textSecondaryLight)),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            '${_fmt(line.amount)}đ',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Color(0xFF1E293B)),
          ),
        ],
      ),
    );
  }

  Widget _summaryRow(String label, String value, {bool bold = false, Color? color, double size = 12}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(child: Text(label, style: TextStyle(fontSize: size, color: AppColors.textSecondaryLight))),
        const SizedBox(width: 12),
        Text(
          value,
          style: TextStyle(
            fontSize: size,
            fontWeight: bold ? FontWeight.bold : FontWeight.w600,
            color: color ?? const Color(0xFF1E293B),
          ),
        ),
      ],
    );
  }

  Widget _buildFormulaItem(InvoiceFormula formula) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(formula.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: Color(0xFF1E293B))),
          for (final step in formula.steps) ...[
            const SizedBox(height: 2),
            Text(step, style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
          ],
        ],
      ),
    );
  }

  Widget _buildStatusBadge(String status) {
    Color color;
    String label;
    switch (status) {
      case 'PAID':
        color = const Color(0xFF059669);
        label = 'Đã thanh toán';
        break;
      case 'PARTIAL':
        color = const Color(0xFF0284C7);
        label = 'Một phần';
        break;
      case 'VOID':
      case 'CANCELLED':
        color = AppColors.danger;
        label = 'Đã hủy';
        break;
      default:
        color = const Color(0xFFD97706);
        label = 'Chưa thanh toán';
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.bold),
      ),
    );
  }
}
