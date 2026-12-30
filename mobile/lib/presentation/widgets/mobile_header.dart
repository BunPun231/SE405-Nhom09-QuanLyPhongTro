import 'package:flutter/material.dart';
import '../../core/constants/app_colors.dart';
import '../../core/models/app_models.dart';
import '../../core/services/motel_service.dart';
import '../../core/session/user_session.dart';

class MobileHeader extends StatefulWidget {
  final UserRole currentRole;
  final String userName;
  final VoidCallback onOpenMenu;
  final VoidCallback onOpenNotifications;
  final int unreadCount;
  final String selectedBuilding;

  const MobileHeader({
    Key? key,
    required this.currentRole,
    this.userName = 'Người dùng',
    required this.onOpenMenu,
    required this.onOpenNotifications,
    this.unreadCount = 0,
    this.selectedBuilding = '',
  }) : super(key: key);

  @override
  State<MobileHeader> createState() => _MobileHeaderState();
}

class _MobileHeaderState extends State<MobileHeader> {
  bool _showSearch = false;
  String _searchQuery = '';
  late String _currentBuilding;
  final _searchController = TextEditingController();
  List<MotelResult> _buildings = [];

  @override
  void initState() {
    super.initState();
    UserSession.displayName.addListener(_onNameChanged);
    _currentBuilding = widget.selectedBuilding;
    _loadBuildings();
  }

  Future<void> _loadBuildings() async {
    // Danh sách khu trọ chỉ dành cho chủ trọ; các role khác sẽ bị backend từ chối (403).
    if (widget.currentRole != UserRole.manager) return;
    try {
      final res = await MotelService.list();
      if (mounted) {
        setState(() {
          _buildings = res.content;
          if (_buildings.isNotEmpty && _currentBuilding == widget.selectedBuilding) {
            _currentBuilding = _buildings.first.name;
          }
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    UserSession.displayName.removeListener(_onNameChanged);
    super.dispose();
  }

  String get _roleTitle {
    switch (widget.currentRole) {
      case UserRole.manager:
        return 'Chủ trọ / Quản lý';
      case UserRole.tenant:
        return 'Khách thuê';
      case UserRole.technician:
        return 'Kỹ thuật viên';
      case UserRole.admin:
        return 'Quản trị viên Hệ thống';
    }
  }

  /// Tên hiển thị: ưu tiên tên đã cập nhật ở màn Hồ sơ cá nhân.
  String get _name => UserSession.displayName.value ?? widget.userName;

  void _onNameChanged() {
    if (mounted) setState(() {});
  }

  String get _avatarLetter {
    final parts = _name.trim().split(' ');
    return parts.isNotEmpty && parts.last.isNotEmpty ? parts.last[0].toUpperCase() : 'U';
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      child: SafeArea(
        bottom: false,
        child: Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(bottom: BorderSide(color: AppColors.borderLight, width: 1)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Top Row: Avatar + Name + Actions
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(
                  children: [
                    // Menu Button
                    _HeaderIconButton(
                      icon: Icons.menu_rounded,
                      tooltip: 'Mở menu',
                      onPressed: widget.onOpenMenu,
                    ),
                    const SizedBox(width: 4),
                    // Avatar (trang trí, tên đã được đọc ở cột bên cạnh)
                    ExcludeSemantics(child: Stack(
                      children: [
                        Container(
                          width: 38, height: 38,
                          decoration: BoxDecoration(
                            color: AppColors.primary.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            _avatarLetter,
                            style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.bold, fontSize: 15),
                          ),
                        ),
                        Positioned(
                          right: 0, bottom: 0,
                          child: Container(
                            width: 10, height: 10,
                            decoration: BoxDecoration(
                              color: AppColors.success,
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 2),
                            ),
                          ),
                        ),
                      ],
                    )),
                    const SizedBox(width: 10),
                    // Name & Role
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_roleTitle, style: const TextStyle(fontSize: 10, color: AppColors.textSecondaryLight, fontWeight: FontWeight.w500)),
                          Text(
                            _name,
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textPrimaryLight),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),

                    // Bell Button
                    Stack(
                      alignment: Alignment.center,
                      children: [
                        _HeaderIconButton(
                          icon: Icons.notifications_none_rounded,
                          tooltip: widget.unreadCount > 0
                              ? 'Thông báo, ${widget.unreadCount} chưa đọc'
                              : 'Thông báo',
                          onPressed: widget.onOpenNotifications,
                        ),
                        if (widget.unreadCount > 0)
                          const Positioned(
                            top: 12, right: 12,
                            child: IgnorePointer(
                              child: SizedBox(
                                width: 8, height: 8,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(color: AppColors.danger, shape: BoxShape.circle),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),



              // Search Bar
              if (_showSearch)
                Padding(
                  padding: const EdgeInsets.only(left: 16, right: 16, bottom: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Container(
                          height: 36,
                          decoration: BoxDecoration(
                            color: AppColors.backgroundLight,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: AppColors.borderLight),
                          ),
                          child: TextField(
                            controller: _searchController,
                            autofocus: true,
                            onChanged: (v) => setState(() => _searchQuery = v),
                            decoration: InputDecoration(
                              hintText: 'Tìm theo phòng, tên khách...',
                              hintStyle: const TextStyle(fontSize: 12, color: AppColors.textSecondaryLight),
                              prefixIcon: const Icon(Icons.search_rounded, size: 16, color: AppColors.textSecondaryLight),
                              suffixIcon: _searchQuery.isNotEmpty
                                  ? IconButton(
                                      tooltip: 'Xóa nội dung tìm kiếm',
                                      onPressed: () { _searchController.clear(); setState(() => _searchQuery = ''); },
                                      icon: const Icon(Icons.close_rounded, size: 14, color: AppColors.textSecondaryLight),
                                    )
                                  : null,
                              border: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(vertical: 8),
                            ),
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      TextButton(
                        onPressed: () => setState(() { _showSearch = false; _searchQuery = ''; _searchController.clear(); }),
                        style: TextButton.styleFrom(foregroundColor: AppColors.textSecondaryLight),
                        child: const Text('Hủy', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Nút biểu tượng trong header: giữ hình 36×36 viền mảnh như thiết kế,
/// nhưng có vùng chạm 48dp, hiệu ứng chạm và nhãn cho TalkBack.
class _HeaderIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  const _HeaderIconButton({required this.icon, required this.tooltip, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, size: 18, color: AppColors.textPrimaryLight),
      style: IconButton.styleFrom(
        backgroundColor: Colors.white,
        fixedSize: const Size(36, 36),
        minimumSize: const Size(36, 36),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.padded,
        side: const BorderSide(color: AppColors.borderLight),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }
}
