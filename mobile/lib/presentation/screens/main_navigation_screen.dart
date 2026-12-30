import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/offline/offline_cache.dart';
import '../../core/offline/offline_prefetch.dart';
import '../../core/offline/offline_sync.dart';
import '../../core/offline/outbox.dart';
import '../../core/offline/outbox_runner.dart';
import '../../core/models/app_models.dart';
import '../../core/network/api_client.dart';
import '../../core/session/user_session.dart';
import '../widgets/mobile_header.dart';
import '../widgets/mobile_bottom_nav.dart';
import '../widgets/mobile_menu_drawer.dart';
import '../widgets/outbox_strip.dart';
import '../widgets/session_expired_strip.dart';
import 'auth/app_router.dart';

// Manager Screens
import 'manager/manager_dashboard_screen.dart';
import 'manager/manager_rooms_screen.dart';
import 'manager/manager_invoices_screen.dart';
import 'manager/manager_utility_reading_screen.dart';
import 'manager/manager_tenants_screen.dart';
import 'manager/manager_contracts_screen.dart';
import 'manager/manager_services_screen.dart';
import 'manager/manager_notifications_screen.dart';
import 'manager/manager_profile_screen.dart';
import 'manager/manager_motels_screen.dart';
import 'manager/manager_reports_screen.dart';
import 'manager/manager_audit_log_screen.dart';
import 'manager/manager_maintenance_screen.dart';
import 'manager/manager_technicians_screen.dart';
import 'manager/manager_devices_screen.dart';

// Tenant Screens
import 'tenant/tenant_home_screen.dart';
import 'tenant/tenant_invoices_screen.dart';
import 'tenant/tenant_maintenance_screen.dart';
import 'tenant/tenant_contract_screen.dart';
import 'tenant/tenant_profile_screen.dart';
import 'tenant/tenant_utility_reading_screen.dart';

// Technician Screens
import 'technician/technician_tasks_screen.dart';
import 'technician/technician_equipment_screen.dart';
import 'technician/technician_profile_screen.dart';

// Admin Screens
import 'admin/admin_dashboard_screen.dart';
import 'admin/admin_users_screen.dart';

class MainNavigationScreen extends StatefulWidget {
  final UserRole initialRole;
  final String userName;

  const MainNavigationScreen({
    Key? key,
    this.initialRole = UserRole.tenant,
    this.userName = 'Người dùng',
  }) : super(key: key);

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  late UserRole _currentRole;
  late String _currentPage;
  bool _isMenuOpen = false;

  /// Trang đã đi qua, để nút Back của Android quay lại thay vì thoát app.
  final List<String> _pageHistory = [];

  /// Chưa có API thông báo cho app: để trống, không hiển thị dữ liệu mẫu.
  final List<NotificationItem> _notifications = [];

  /// Tải sẵn định kỳ và dò mạng khi đang offline.
  late final _offlineSync = OfflineSync(widget.initialRole);

  /// Gửi các mục lưu lúc mất mạng.
  final _outboxRunner = OutboxRunner();
  StreamSubscription<int>? _flushedSub;

  // Nhớ tài khoản đang dùng: có màn hình xóa phiên trước khi gọi đăng xuất.
  String? _userId;
  String? _tenantId;

  @override
  void dispose() {
    _offlineSync.dispose();
    _flushedSub?.cancel();
    _outboxRunner.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _currentRole = widget.initialRole;
    UserSession.displayName.value = widget.userName;
    _offlineSync.start();
    // Đang có mạng thì tải sẵn các danh sách chính để xem được khi mất mạng.
    WidgetsBinding.instance.addPostFrameCallback((_) => OfflinePrefetch.run(widget.initialRole));
    _currentPage = _defaultPageForRole(widget.initialRole);
    _userId = ApiClient.userId;
    _tenantId = ApiClient.tenantId;
    _flushedSub = Outbox.flushed.listen((n) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Đã gửi $n mục đã lưu trên máy.')));
    });
    _outboxRunner.start();
  }

  String _defaultPageForRole(UserRole role) {
    switch (role) {
      case UserRole.manager: return 'dashboard';
      case UserRole.tenant: return 'home';
      case UserRole.technician: return 'tasks';
      case UserRole.admin: return 'admin-dashboard';
    }
  }

  /// Hết phiên: về trang đăng nhập mà không gọi đăng xuất, để giữ bản lưu offline.
  void _signInAgain() {
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const AppRouter()),
      (route) => false,
    );
  }

  Future<void> _handleLogout() async {
    final messenger = ScaffoldMessenger.of(context);
    final signedIn = ApiClient.userId != null;
    final queued = await Outbox.count(
      userId: signedIn ? ApiClient.userId : _userId,
      tenantId: signedIn ? ApiClient.tenantId : _tenantId,
    );
    // Hỏi trước khi xóa phiên: người dùng có thể muốn đợi gửi xong, hoặc đang mất mạng
    // nên đăng xuất rồi sẽ không vào lại được.
    final offline = OfflineStatus.savedAt.value != null;
    if ((queued > 0 || offline) && (!mounted || !await _confirmLogout(queued, offline: offline))) return;
    await ApiClient.logout();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('user_role');
    await prefs.remove('user_fullname');
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const AppRouter()),
      (route) => false,
    );
    if (queued > 0) {
      messenger.showSnackBar(SnackBar(content: Text('Còn $queued mục chưa gửi, sẽ gửi khi bạn đăng nhập lại.')));
    }
  }

  Future<bool> _confirmLogout(int queued, {required bool offline}) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(queued > 0 ? 'Còn $queued mục chưa gửi' : 'Đang không có mạng'),
        content: Text([
          if (queued > 0)
            'Các mục này vẫn nằm trên điện thoại và sẽ được gửi khi bạn đăng nhập lại đúng tài khoản này.',
          if (offline)
            'Đăng xuất bây giờ thì phải có mạng mới đăng nhập lại được, và dữ liệu xem khi mất mạng sẽ bị xóa khỏi máy.',
        ].join('\n\n')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Ở lại')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Vẫn đăng xuất')),
        ],
      ),
    );
    return ok == true;
  }

  void _navigateTo(String page) {
    if (page == 'quick-action') {
      _showQuickActionSheet();
      return;
    }
    if (page == _currentPage) return;
    setState(() {
      _pageHistory.remove(page);
      _pageHistory.add(_currentPage);
      _currentPage = page;
    });
  }

  /// Back: đóng menu nếu đang mở, rồi quay lại trang trước; chỉ thoát app
  /// khi đã ở trang mặc định của vai trò.
  bool get _canExitOnBack =>
      !_isMenuOpen && _pageHistory.isEmpty && _currentPage == _defaultPageForRole(_currentRole);

  void _handleBack() {
    setState(() {
      if (_isMenuOpen) {
        _isMenuOpen = false;
      } else if (_pageHistory.isNotEmpty) {
        _currentPage = _pageHistory.removeLast();
      } else {
        _currentPage = _defaultPageForRole(_currentRole);
      }
    });
  }


  void _showQuickActionSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (context) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Tạo mới nhanh', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 16),
          _quickActionTile(context, Icons.meeting_room_rounded, 'Thêm phòng mới', 'rooms'),
          _quickActionTile(context, Icons.receipt_long_rounded, 'Lập hóa đơn', 'invoices'),
          _quickActionTile(context, Icons.bolt_rounded, 'Ghi điện nước', 'utility-reading'),
          _quickActionTile(context, Icons.people_alt_rounded, 'Thêm khách thuê', 'tenants'),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }

  Widget _quickActionTile(BuildContext context, IconData icon, String label, String page) {
    return ListTile(
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(color: const Color(0xFF2563EB).withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)),
        child: Icon(icon, color: const Color(0xFF2563EB), size: 20),
      ),
      title: Text(label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
      trailing: const Icon(Icons.chevron_right_rounded, size: 18),
      onTap: () { Navigator.pop(context); _navigateTo(page); },
    );
  }

  void _showNotificationsSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (context) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Thông Báo Mới', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const Divider(),
          if (_notifications.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Row(children: [
                Icon(Icons.notifications_none_rounded, color: Color(0xFF64748B)),
                SizedBox(width: 12),
                Expanded(child: Text('Chưa có thông báo nào.', style: TextStyle(fontSize: 14, color: Color(0xFF64748B)))),
              ]),
            ),
          ..._notifications.map((n) => ListTile(
            contentPadding: EdgeInsets.zero,
            leading: CircleAvatar(
              backgroundColor: n.unread ? const Color(0xFF2563EB).withValues(alpha: 0.1) : Colors.grey.withValues(alpha: 0.1),
              child: Icon(Icons.notifications_active_rounded, color: n.unread ? const Color(0xFF2563EB) : Colors.grey, size: 18),
            ),
            title: Text(n.title, style: TextStyle(fontWeight: n.unread ? FontWeight.bold : FontWeight.normal, fontSize: 13)),
            subtitle: Text(n.desc, style: const TextStyle(fontSize: 11)),
            trailing: Text(n.time, style: const TextStyle(fontSize: 10, color: Colors.grey)),
          )),
        ]),
      ),
    );
  }

  Widget _buildBody() {
    switch (_currentRole) {
      case UserRole.manager:
        switch (_currentPage) {
          case 'dashboard': return ManagerDashboardScreen(onNavigate: _navigateTo);
          case 'motels': return const ManagerMotelsScreen();
          case 'rooms': return const ManagerRoomsScreen();
          case 'tenants': return const ManagerTenantsScreen();
          case 'contracts': return const ManagerContractsScreen();
          case 'invoices': return const ManagerInvoicesScreen();
          case 'utility-reading': return const ManagerUtilityReadingScreen();
          case 'maintenance': return const ManagerMaintenanceScreen();
          case 'technicians': return const ManagerTechniciansScreen();
          case 'devices': return const ManagerDevicesScreen();
          case 'services': return const ManagerServicesScreen();
          case 'broadcast': return const ManagerNotificationsScreen();
          case 'analytics': return const ManagerReportsScreen();
          case 'audit-log': return const ManagerAuditLogScreen();
          case 'profile': return ManagerProfileScreen(onLogout: _handleLogout);
          default: return ManagerDashboardScreen(onNavigate: _navigateTo);
        }
      case UserRole.tenant:
        switch (_currentPage) {
          case 'home': return TenantHomeScreen(onNavigateTab: (i) { const pages = ['home','invoices','maintenance','contract','utility-reading','profile']; if (i < pages.length) _navigateTo(pages[i]); });
          case 'invoices': return const TenantInvoicesScreen();
          case 'utility-reading': return const TenantUtilityReadingScreen();
          case 'maintenance': return const TenantMaintenanceScreen();
          case 'contract': return const TenantContractScreen();
          case 'profile': return TenantProfileScreen(onLogout: _handleLogout);
          default: return TenantHomeScreen(onNavigateTab: (i) { const pages = ['home','invoices','maintenance','contract','utility-reading','profile']; if (i < pages.length) _navigateTo(pages[i]); });
        }
      case UserRole.technician:
        switch (_currentPage) {
          case 'tasks': return const TechnicianTasksScreen();
          case 'equipment': return const TechnicianEquipmentScreen();
          case 'profile': return TechnicianProfileScreen(onLogout: _handleLogout);
          default: return const TechnicianTasksScreen();
        }
      case UserRole.admin:
        switch (_currentPage) {
          case 'admin-dashboard': return AdminDashboardScreen(onNavigate: _navigateTo);
          case 'admin-users': return const AdminUsersScreen();
          case 'audit-log': return const ManagerAuditLogScreen(systemWide: true);
          case 'profile': return ManagerProfileScreen(onLogout: _handleLogout);
          default: return AdminDashboardScreen(onNavigate: _navigateTo);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _canExitOnBack,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleBack();
      },
      child: Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: Stack(
        children: [
          Column(
            children: [
              MobileHeader(
                currentRole: _currentRole,
                userName: widget.userName,
                onOpenMenu: () => setState(() => _isMenuOpen = true),
                onOpenNotifications: _showNotificationsSheet,
                unreadCount: _notifications.where((n) => n.unread).length,
              ),
              ValueListenableBuilder<bool>(
                valueListenable: ApiClient.sessionExpired,
                builder: (context, expired, _) => expired
                    ? SessionExpiredStrip(userId: _userId, tenantId: _tenantId, onTap: _signInAgain)
                    : const OutboxStrip(),
              ),
              // Main body
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(
                    bottom: 64 + MediaQuery.of(context).padding.bottom,
                  ),
                  // Chuyển trang mượt (fade) thay vì thay cứng gây nháy màn hình.
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    switchInCurve: Curves.easeOut,
                    switchOutCurve: Curves.easeIn,
                    layoutBuilder: (current, previous) => Stack(
                      fit: StackFit.expand,
                      children: [...previous, if (current != null) current],
                    ),
                    transitionBuilder: (child, animation) => FadeTransition(opacity: animation, child: child),
                    child: KeyedSubtree(
                      key: ValueKey('${_currentRole.name}-$_currentPage'),
                      child: _buildBody(),
                    ),
                  ),
                ),
              ),
            ],
          ),
          // Bottom Nav overlaid
          Positioned(
            left: 0, right: 0, bottom: 0,
            child: MobileBottomNav(
              currentRole: _currentRole,
              currentPage: _currentPage,
              onNavigate: _navigateTo,
            ),
          ),
          // Menu Drawer
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            child: _isMenuOpen
                ? MobileMenuDrawer(
                    key: const ValueKey('menu'),
                    isOpen: _isMenuOpen,
                    onClose: () => setState(() => _isMenuOpen = false),
                    currentRole: _currentRole,
                    currentPage: _currentPage,
                    onNavigate: _navigateTo,
                    onLogout: _handleLogout,
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
      ),
    );
  }
}
