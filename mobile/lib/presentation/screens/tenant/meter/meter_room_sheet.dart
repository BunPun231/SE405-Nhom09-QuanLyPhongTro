import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/offline/offline_writes.dart';
import '../../../../core/offline/outbox.dart';
import '../../../../core/services/meter_reading_service.dart';
import '../../../../core/utils/media_helper.dart';
import '../../../widgets/meter_ocr_preview_dialog.dart';
import '../../../widgets/ocr_image_picker.dart';
import '../../../widgets/proof_image.dart';
import 'meter_widgets.dart';

/// Một dịch vụ của phòng trong bảng ghi chỉ số.
class MeterRoomItem {
  final int serviceId;
  final String serviceName;
  final String? unit;
  final double? oldReading;

  /// Bản ghi hiện có của kỳ này, nếu có.
  final MeterReading? reading;

  /// Số đã ghi còn nằm trên máy, nếu có.
  final OutboxItem? queued;

  const MeterRoomItem({
    required this.serviceId,
    required this.serviceName,
    this.unit,
    this.oldReading,
    this.reading,
    this.queued,
  });

  bool get isApproved => reading?.isApproved ?? false;
}

/// Ghi mọi dịch vụ của một phòng trong một lần: chụp đồng hồ để đọc số hoặc nhập tay, ảnh không bắt buộc.
/// Trả về `true` khi đã lưu ít nhất một chỉ số (lên máy chủ hoặc trên máy khi mất mạng).
Future<bool> showMeterRoomSheet(
  BuildContext context, {
  required int roomId,
  required String roomLabel,
  required String monthKey,
  required List<MeterRoomItem> items,
  required bool isManager,
}) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    isDismissible: false,
    enableDrag: false,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (_) => MeterRoomSheet(
      roomId: roomId,
      roomLabel: roomLabel,
      monthKey: monthKey,
      items: items,
      isManager: isManager,
    ),
  );
  return saved ?? false;
}

class MeterRoomSheet extends StatefulWidget {
  final int roomId;
  final String roomLabel;
  final String monthKey;
  final List<MeterRoomItem> items;
  final bool isManager;

  const MeterRoomSheet({
    super.key,
    required this.roomId,
    required this.roomLabel,
    required this.monthKey,
    required this.items,
    required this.isManager,
  });

  @override
  State<MeterRoomSheet> createState() => _MeterRoomSheetState();
}

class _MeterRoomSheetState extends State<MeterRoomSheet> {
  final _controllers = <int, TextEditingController>{};

  /// Ảnh vừa chọn (data URL). Ảnh đã gửi trước đó được máy chủ giữ nguyên nếu không đổi.
  final _newImages = <int, String>{};
  final _errors = <int, String>{};
  final _savedIds = <int>{};

  /// Dịch vụ đang nén ảnh vừa quét; chờ xong mới cho lưu để không mất ảnh.
  final _preparing = <int>{};
  bool _savedOffline = false;
  bool _saving = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    for (final item in widget.items) {
      final r = item.reading;
      _controllers[item.serviceId] =
          TextEditingController(
              text: item.queued != null
                  ? _plain(QueuedMeters.valueOf(item.queued!))
                  : r?.newReading == null || r!.isRejected
                      ? ''
                      : _plain(r.newReading!));
    }
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  static String _plain(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  bool _isLocked(MeterRoomItem item) => item.isApproved || _savedIds.contains(item.serviceId);

  /// Khách không cần gửi lại số đang chờ duyệt mà chưa sửa gì. Quản lý lưu lại nghĩa là chốt số đó.
  /// Số đang chờ gửi mà không đổi thì để nguyên, lưu lại sẽ làm mất ảnh đi kèm.
  bool _isUnchanged(MeterRoomItem item, double value) =>
      (item.queued != null && QueuedMeters.valueOf(item.queued!) == value && !_newImages.containsKey(item.serviceId)) ||
      item.queued == null &&
      !widget.isManager &&
      (item.reading?.isPending ?? false) &&
      item.reading!.newReading == value &&
      !_newImages.containsKey(item.serviceId);

  /// Luồng của nhánh AI_OCR: chụp/chọn ảnh → OCR trên máy → xác nhận → điền chỉ số và ảnh minh chứng.
  Future<void> _captureAndOcr(MeterRoomItem item) async {
    final id = item.serviceId;
    final path = await pickImagePath(context);
    if (path == null || !mounted) return;
    final result = await showMeterOcrPreviewDialog(
      context: context,
      originalPath: path,
      oldReading: item.oldReading,
    );
    if (result == null || !mounted) return;
    setState(() {
      if (result.reading != null) _controllers[id]!.text = _plain(result.reading!);
      _errors.remove(id);
      _preparing.add(id);
    });
    try {
      final img = await MediaHelper.compressForUpload(result.originalPath);
      if (mounted) setState(() => _newImages[id] = 'data:${MeterRules.mimeTypeFor(img.name)};base64,${img.base64}');
    } catch (_) {
      if (mounted) setState(() => _errors[id] = 'Không mở được ảnh. Vui lòng chụp lại.');
    } finally {
      if (mounted) setState(() => _preparing.remove(id));
    }
  }

  Future<void> _save() async {
    final toSave = <MeterRoomItem, double>{};
    final errors = <int, String>{};
    for (final item in widget.items) {
      if (_isLocked(item)) continue;
      final text = _controllers[item.serviceId]!.text;
      if (text.trim().isEmpty && !_newImages.containsKey(item.serviceId)) continue;
      final error = MeterRules.validateNewReading(item.oldReading, text);
      if (error != null) {
        errors[item.serviceId] = error;
        continue;
      }
      final value = MeterRules.parseInput(text)!;
      if (!_isUnchanged(item, value)) toSave[item] = value;
    }
    setState(() {
      _errors
        ..clear()
        ..addAll(errors);
      _message = errors.isEmpty && toSave.isEmpty ? 'Vui lòng nhập ít nhất một chỉ số mới.' : null;
    });
    if (errors.isNotEmpty || toSave.isEmpty) return;

    setState(() => _saving = true);
    for (final MapEntry(key: item, value: value) in toSave.entries) {
      final image = _newImages[item.serviceId];
      try {
        final saved = await OfflineWrites.submitMeter(
          roomId: widget.roomId,
          roomLabel: widget.roomLabel,
          serviceId: item.serviceId,
          serviceName: item.serviceName,
          unit: item.unit,
          billingMonth: '${widget.monthKey}-01',
          newReading: value,
          base64Image: image?.substring(image.indexOf(',') + 1),
          mimeType: image?.substring('data:'.length, image.indexOf(';')),
        );
        _savedIds.add(item.serviceId);
        if (saved == null) _savedOffline = true;
      } catch (e) {
        _errors[item.serviceId] = 'Chưa lưu được: ${meterErrorText(e)}';
      }
    }
    if (!mounted) return;
    // Chỉ đóng khi mọi số đã lưu, để lỗi mạng không làm mất số và ảnh vừa nhập.
    if (_errors.isNotEmpty) {
      setState(() => _saving = false);
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(_savedOffline
          ? 'Chưa có mạng. Đã lưu trên máy, sẽ tự gửi khi có mạng.'
          : widget.isManager
              ? 'Đã chốt chỉ số phòng ${widget.roomLabel}.'
              : 'Đã gửi chỉ số. Chờ quản lý duyệt.'),
      backgroundColor: _savedOffline ? null : MeterTone.successText,
      behavior: SnackBarBehavior.floating,
    ));
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_saving,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Ghi chỉ số phòng ${widget.roomLabel}',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: MeterTone.heading)),
            const SizedBox(height: 2),
            Text(
              '${MeterRules.monthLabel(widget.monthKey)}'
              '${widget.isManager ? '. Số do quản lý ghi được duyệt ngay.' : '. Quản lý sẽ duyệt số bạn gửi.'}',
              style: const TextStyle(fontSize: 13, color: AppColors.textSecondaryLight),
            ),
            const SizedBox(height: 16),
            Flexible(
              child: SingleChildScrollView(
                child: Column(children: [for (final item in widget.items) _itemCard(item)]),
              ),
            ),
            if (_message != null) ...[
              const SizedBox(height: 8),
              Text(_message!, style: const TextStyle(fontSize: 13, color: MeterTone.dangerText)),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _saving ? null : () => Navigator.pop(context, _savedIds.isNotEmpty),
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 50)),
                    child: const Text('Đóng'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    onPressed: _saving || _preparing.isNotEmpty ? null : _save,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 50),
                      backgroundColor: AppColors.primary,
                    ),
                    child: Text(_saving
                        ? 'Đang lưu...'
                        : widget.isManager
                            ? 'Lưu tất cả'
                            : 'Gửi tất cả'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _itemCard(MeterRoomItem item) {
    final id = item.serviceId;
    final locked = _isLocked(item);
    final unit = item.unit == null || item.unit!.isEmpty ? '' : ' ${item.unit}';
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.backgroundLight,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderLight),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              MeterServiceIcon(item.serviceName, size: 36),
              const SizedBox(width: 10),
              Expanded(
                child: Text(item.serviceName,
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: MeterTone.heading)),
              ),
              MeterStatusBadge(item.queued != null ? MeterStatus.queued : item.reading?.status),
            ],
          ),
          const SizedBox(height: 10),
          Text('Chỉ số cũ: ${MeterRules.formatReading(item.oldReading)}$unit',
              style: const TextStyle(fontSize: 13, color: AppColors.textSecondaryLight)),
          const SizedBox(height: 10),
          if (locked)
            Text(
              item.isApproved
                  ? 'Đã chốt: ${MeterRules.formatReading(item.reading?.newReading)}$unit'
                  : 'Đã lưu: ${_controllers[id]!.text}$unit',
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: MeterTone.successText),
            )
          else ...[
            TextField(
              key: ValueKey('meter-room-input-$id'),
              controller: _controllers[id],
              enabled: !_saving,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) {
                if (_errors.remove(id) != null) setState(() {});
              },
              decoration: InputDecoration(
                labelText: 'Chỉ số mới',
                suffixText: unit.trim(),
                errorText: _errors[id],
                errorMaxLines: 3,
                filled: true,
                fillColor: Colors.white,
                suffixIcon: _preparing.contains(id)
                    ? const Padding(
                        padding: EdgeInsets.all(14),
                        child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                      )
                    : IconButton(
                        onPressed: _saving ? null : () => _captureAndOcr(item),
                        icon: const Icon(Icons.camera_alt_outlined, color: AppColors.primary),
                        tooltip: 'Chụp đồng hồ (OCR)',
                      ),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
            const SizedBox(height: 10),
            ProofImageField(
              label: 'Ảnh đồng hồ (không bắt buộc)',
              value: _newImages[id] ?? item.reading?.imageUrl,
              maxSize: 900,
              onChanged: (v) {
                if (!_saving) setState(() => _newImages[id] = v);
              },
            ),
          ],
        ],
      ),
    );
  }
}
