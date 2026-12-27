import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/network/api_client.dart';
import '../../../core/offline/gate_scans.dart';
import '../../../core/offline/outbox_runner.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/face_recognition_service.dart';
import '../../../core/utils/error_text.dart';
import 'gate_access_scan_screen.dart';

const _managerRoles = {'MANAGER', 'OWNER'};

/// Máy quét cổng: cần tài khoản quản lý đăng nhập một lần. Phiên hết hạn vẫn quét tiếp
/// bằng khuôn mặt đã lưu và giữ lượt quét để gửi khi đăng nhập lại.
class GateKiosk extends StatefulWidget {
  /// Màn hình quét (kiểm thử thay bằng widget khác vì không có camera).
  final Widget Function(VoidCallback onSignInAgain)? scanner;
  const GateKiosk({super.key, this.scanner});

  @override
  State<GateKiosk> createState() => _GateKioskState();
}

class _GateKioskState extends State<GateKiosk> {
  final _runner = OutboxRunner();

  /// null trong lúc đang đọc phiên đã lưu.
  bool? _ready;

  @override
  void initState() {
    super.initState();
    _check();
  }

  @override
  void dispose() {
    _runner.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    final prefs = await SharedPreferences.getInstance();
    final owner = await GateScans.owner();
    final bool ready;
    if (ApiClient.accessToken != null) {
      ready = _managerRoles.contains(prefs.getString('user_role')?.toUpperCase());
      if (ready) await GateScans.rememberOwner();
    } else {
      // Phiên hết hạn từ trước: vẫn quét cho chủ máy cũ.
      ready = owner != null;
      if (ready) ApiClient.sessionExpired.value = true;
    }
    if (!mounted) return;
    _runner.start();
    setState(() => _ready = ready);
  }

  void _signInAgain() {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (routeContext) => GateSignInScreen(onSignedIn: () {
        Navigator.of(routeContext).pop();
        unawaited(FaceRecognitionService.preloadFaces());
      }),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final ready = _ready;
    if (ready == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (!ready) return GateSignInScreen(onSignedIn: () => setState(() => _ready = true));
    return widget.scanner?.call(_signInAgain) ??
        GateAccessScanScreen(kioskMode: true, onSignInAgain: _signInAgain);
  }
}

class GateSignInScreen extends StatefulWidget {
  final VoidCallback onSignedIn;
  const GateSignInScreen({super.key, required this.onSignedIn});

  @override
  State<GateSignInScreen> createState() => _GateSignInScreenState();
}

class _GateSignInScreenState extends State<GateSignInScreen> {
  final _phone = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _phone.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    final identity = _phone.text.trim();
    final password = _password.text.trim();
    if (identity.isEmpty || password.isEmpty) {
      setState(() => _error = 'Vui lòng nhập đầy đủ số điện thoại và mật khẩu.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final auth = await AuthService.login(identity, password, roles: _managerRoles);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('user_role', auth.role);
      await prefs.setString('user_fullname', auth.fullName);
      await GateScans.rememberOwner();
      if (mounted) widget.onSignedIn();
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Đăng nhập máy quét cổng',
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                const Text('Dùng tài khoản quản lý khu trọ', textAlign: TextAlign.center),
                const SizedBox(height: 24),
                TextField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'Số điện thoại', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _password,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Mật khẩu', border: OutlineInputBorder()),
                  onSubmitted: (_) => _signIn(),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: const TextStyle(color: Colors.redAccent)),
                ],
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: _busy ? null : _signIn,
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  child: Text(_busy ? 'Đang đăng nhập...' : 'Đăng nhập'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
