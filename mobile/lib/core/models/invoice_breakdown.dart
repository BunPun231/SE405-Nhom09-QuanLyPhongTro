import 'dart:convert';
import 'dart:math' as math;

import '../services/invoice_service.dart';

/// Một dòng phí trong chi tiết hóa đơn.
class InvoiceFeeLine {
  final String name;
  final String typeLabel;

  /// Lượng dùng, ví dụ "Chỉ số: 100 → 120 (dùng 20 số)". Null với phí cố định.
  final String? usage;
  final String? unitPrice;
  final double amount;

  const InvoiceFeeLine({required this.name, required this.typeLabel, this.usage, this.unitPrice, required this.amount});
}

/// Các bước tính tiền của một dịch vụ, lấy từ bản chụp lúc xuất hóa đơn.
class InvoiceFormula {
  final String name;
  final List<String> steps;

  const InvoiceFormula(this.name, this.steps);
}

/// Giải thích tổng tiền của hóa đơn được cộng từ những khoản nào.
class InvoiceBreakdown {
  final List<InvoiceFeeLine> lines;

  /// Rỗng với hóa đơn tất toán vì backend không lưu bản chụp cách tính cho loại này.
  final List<InvoiceFormula> formulas;

  const InvoiceBreakdown(this.lines, this.formulas);

  factory InvoiceBreakdown.of(InvoiceResult inv) {
    final items = _snapshotItems(inv.calculationSnapshot);
    final lines = inv.details.isNotEmpty
        ? inv.details.map((d) => _lineFromDetail(d, items, inv.isSettlement)).toList()
        : items.map(_lineFromSnapshot).toList();

    // Hóa đơn tất toán cũ lưu dịch vụ theo giá cả tháng trong khi tổng tiền đã tính theo ngày ở.
    if (inv.isSettlement && lines.isNotEmpty) {
      final diff = inv.totalAmount - lines.fold<double>(0, (s, l) => s + l.amount);
      if (diff.abs() >= 1) {
        lines.add(InvoiceFeeLine(name: 'Điều chỉnh theo số ngày ở', typeLabel: 'Tính theo ngày', amount: diff));
      }
    }
    return InvoiceBreakdown(lines, items.map(_formulaOf).toList());
  }
}

const _typeLabels = {
  'FIXED': 'Cố định',
  'PER_PERSON': 'Theo người',
  'PER_INDEX': 'Theo chỉ số',
  'PER_QUANTITY': 'Theo số lượng',
  'METERED': 'Theo chỉ số',
  'TIERED': 'Lũy tiến bậc thang',
};

/// Backend ghi chỉ số hoặc bậc giá vào mô tả của khoản tính theo đồng hồ.
final _meterDescription = RegExp(r'\((CS cũ:|Bậc \d)');

String _fmt(double v) => v.toStringAsFixed(0).replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (m) => '${m[1]}.');

/// Số lượng/chỉ số: bỏ phần thập phân khi là số nguyên.
String _qty(double v) => v == v.roundToDouble() ? _fmt(v) : v.toStringAsFixed(2).replaceFirst('.', ',');

double? _num(Object? v) => (v as num?)?.toDouble();

bool _isMeter(String type) => type == 'PER_INDEX' || type == 'METERED';

String _meterUnit(String name) => name.toLowerCase().contains('nước') ? 'khối' : 'số';

List<Map<String, dynamic>> _snapshotItems(String? snapshot) {
  if (snapshot == null || snapshot.isEmpty) return const [];
  try {
    final items = (jsonDecode(snapshot) as Map<String, dynamic>)['items'];
    return items is List ? items.whereType<Map<String, dynamic>>().toList() : const [];
  } catch (_) {
    return const [];
  }
}

InvoiceFeeLine _lineFromDetail(InvoiceDetail d, List<Map<String, dynamic>> items, bool isSettlement) {
  Map<String, dynamic>? match;
  for (final item in items) {
    final name = (item['serviceName'] ?? '').toString().toLowerCase();
    if ((d.serviceId != 0 && item['serviceId'] == d.serviceId) || name == d.serviceName.toLowerCase()) {
      match = item;
      break;
    }
  }

  final quantity = d.consumption ?? 1;
  final amount = d.totalCost != 0 ? d.totalCost : quantity * d.unitPrice;

  if (match != null) {
    final serviceName = (match['serviceName'] ?? '').toString();
    return _line(
      // Chỉ số đã hiện ở dòng riêng nên không lặp lại trong tên.
      name: d.serviceName.contains('(CS cũ:') || d.serviceName.isEmpty ? serviceName : d.serviceName,
      type: (match['chargeType'] ?? 'FIXED').toString(),
      quantity: quantity,
      unitPrice: d.unitPrice,
      amount: amount,
      oldReading: _num(match['oldReading']),
      newReading: _num(match['newReading']),
    );
  }

  final name = d.serviceName.isNotEmpty ? d.serviceName : 'Khoản phí khác';
  if (_meterDescription.hasMatch(name)) {
    return _line(name: name, type: 'PER_INDEX', quantity: quantity, unitPrice: d.unitPrice, amount: amount);
  }
  final label = name.toLowerCase().startsWith('tiền phòng')
      ? 'Tiền phòng'
      : d.serviceId != 0
          ? 'Dịch vụ'
          : isSettlement
              ? 'Đền bù hư hại'
              : 'Cố định';
  return InvoiceFeeLine(
    name: name,
    typeLabel: label,
    usage: quantity == 1 ? null : 'Số lượng: ${_qty(quantity)}',
    unitPrice: quantity == 1 ? null : 'Đơn giá: ${_fmt(d.unitPrice)}đ',
    amount: amount,
  );
}

InvoiceFeeLine _lineFromSnapshot(Map<String, dynamic> item) {
  final type = (item['chargeType'] ?? 'FIXED').toString();
  final oldR = _num(item['oldReading']);
  final newR = _num(item['newReading']);
  final price = _num(item['basePrice']) ?? 0;
  final quantity = _isMeter(type)
      ? _consumption(item)
      : type == 'PER_PERSON'
          ? _num(item['activeResidents']) ?? 1
          : type == 'PER_QUANTITY'
              ? _num(item['quantity']) ?? 1
              : 1.0;
  final tiers = _isMeter(type) ? _splitTiers(item, quantity) : const <_TierUse>[];
  return _line(
    name: (item['serviceName'] ?? 'Dịch vụ').toString(),
    type: type,
    quantity: quantity,
    unitPrice: tiers.isEmpty ? price : null,
    amount: tiers.isEmpty ? quantity * price : tiers.fold(0, (s, t) => s + t.cost),
    oldReading: oldR,
    newReading: newR,
  );
}

InvoiceFeeLine _line({
  required String name,
  required String type,
  required double quantity,
  required double? unitPrice,
  required double amount,
  double? oldReading,
  double? newReading,
}) {
  String? usage;
  String per = '';
  if (_isMeter(type)) {
    final unit = _meterUnit(name);
    per = '/$unit';
    // Với giá bậc thang mỗi bậc là một dòng, nên khoảng chỉ số chỉ đúng khi dòng này gồm toàn bộ lượng dùng.
    final wholeRange =
        oldReading != null && newReading != null && (newReading - oldReading - quantity).abs() < 0.01;
    usage = wholeRange
        ? 'Chỉ số: ${_qty(oldReading)} → ${_qty(newReading)} (dùng ${_qty(quantity)} $unit)'
        : 'Tiêu thụ: ${_qty(quantity)} $unit';
  } else if (type == 'PER_PERSON') {
    per = '/người';
    usage = 'Số người: ${_qty(quantity)}';
  } else if (type == 'PER_QUANTITY') {
    usage = 'Số lượng: ${_qty(quantity)}';
  }
  return InvoiceFeeLine(
    name: name,
    typeLabel: _typeLabels[type] ?? 'Cố định',
    usage: usage,
    unitPrice: usage == null || unitPrice == null ? null : 'Đơn giá: ${_fmt(unitPrice)}đ$per',
    amount: amount,
  );
}

InvoiceFormula _formulaOf(Map<String, dynamic> item) {
  final name = (item['serviceName'] ?? 'Dịch vụ').toString();
  final type = (item['chargeType'] ?? 'FIXED').toString();
  final price = _num(item['basePrice']) ?? 0;

  if (type == 'PER_PERSON') {
    final people = _num(item['activeResidents']) ?? 1;
    return InvoiceFormula(name, ['${_fmt(price)}đ/người × ${_qty(people)} người = ${_fmt(price * people)}đ']);
  }
  if (type == 'PER_QUANTITY') {
    final qty = _num(item['quantity']) ?? 1;
    return InvoiceFormula(name, ['${_fmt(price)}đ × ${_qty(qty)} = ${_fmt(price * qty)}đ']);
  }
  if (_isMeter(type)) {
    final unit = _meterUnit(name);
    final used = _consumption(item);
    final tiers = _splitTiers(item, used);
    return InvoiceFormula(name, [
      'Tiêu thụ: ${_qty(_num(item['newReading']) ?? 0)} - ${_qty(_num(item['oldReading']) ?? 0)} = ${_qty(used)} $unit',
      if (tiers.isEmpty) '${_qty(used)} $unit × ${_fmt(price)}đ = ${_fmt(used * price)}đ',
      for (final t in tiers)
        'Bậc ${t.index} (${_qty(t.start)} → ${t.end != null ? _qty(t.end!) : 'trở lên'}): '
            '${_qty(t.quantity)} × ${_fmt(t.price)}đ = ${_fmt(t.cost)}đ',
      if (tiers.length > 1) 'Cộng: ${_fmt(tiers.fold(0, (s, t) => s + t.cost))}đ',
    ]);
  }
  return InvoiceFormula(name, ['Phí cố định hàng tháng = ${_fmt(price)}đ']);
}

double _consumption(Map<String, dynamic> item) =>
    math.max(0, (_num(item['newReading']) ?? 0) - (_num(item['oldReading']) ?? 0));

class _TierUse {
  final int index;
  final double start;
  final double? end;
  final double quantity;
  final double price;

  const _TierUse(this.index, this.start, this.end, this.quantity, this.price);

  double get cost => quantity * price;
}

/// Chia lượng dùng vào từng bậc giá, cùng cách với TieredBillingStrategy ở backend.
List<_TierUse> _splitTiers(Map<String, dynamic> item, double used) {
  final raw = item['pricingTiers'];
  if (raw is! List) return const [];
  final tiers = raw
      .whereType<Map<String, dynamic>>()
      .where((t) => t['tierStart'] != null && t['pricePerUnit'] != null)
      .toList()
    ..sort((a, b) => _num(a['tierStart'])!.compareTo(_num(b['tierStart'])!));

  final result = <_TierUse>[];
  var remaining = used;
  for (var i = 0; i < tiers.length && remaining > 0; i++) {
    final start = _num(tiers[i]['tierStart'])!;
    final end = _num(tiers[i]['tierEnd']);
    if (end != null && end <= start) continue;
    final quantity = end == null ? remaining : math.min(remaining, end - start);
    result.add(_TierUse(i + 1, start, end, quantity, _num(tiers[i]['pricePerUnit'])!));
    remaining -= quantity;
  }
  return result;
}
