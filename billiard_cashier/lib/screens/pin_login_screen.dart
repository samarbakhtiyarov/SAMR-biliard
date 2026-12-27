import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../services/database_service.dart';
import '../services/sync_service.dart';
import 'dashboard_screen.dart';

class PinLoginScreen extends StatefulWidget {
  const PinLoginScreen({super.key});

  @override
  State<PinLoginScreen> createState() => _PinLoginScreenState();
}

class _PinLoginScreenState extends State<PinLoginScreen> {
  String _pin = '';
  String? _error;
  bool _isAuthenticating = false;
  String _lang = 'UZ'; // 'UZ' | 'RU'
  String _clubName = 'Samar Biliard';
  String _clubCode = '48770';
  final TextEditingController _clubCtrl = TextEditingController(text: '48770');

  @override
  void initState() {
    super.initState();
    _loadSavedClub();
  }

  Future<void> _loadSavedClub() async {
    final code = await DatabaseService.instance.getSetting('club_code');
    final name = await DatabaseService.instance.getSetting('club_name');
    if (!mounted || code == null || code.isEmpty) return;
    setState(() {
      _clubCode = code;
      _clubName = name ?? 'Klub #$code';
      _clubCtrl.text = code;
    });
  }

  void _onDigit(String digit) async {
    if (_pin.length >= 4 || _isAuthenticating) return;
    setState(() {
      _pin += digit;
      _error = null;
    });

    if (_pin.length == 4) {
      setState(() => _isAuthenticating = true);
      Cashier? cashier;
      String? apiError;

      if (SyncService.instance.isOnline.value) {
        // 1. Internet bo'lsa DOIM server bazasidan tekshiramiz (yangi/o'zgargan/bloklangan PIN)
        try {
          final data = await ApiService.instance.loginWithPin(
            clubCode: _clubCode,
            pin: _pin,
          );
          final user = data['user'] as Map<String, dynamic>?;
          if (user != null) {
            cashier = Cashier(
              id: user['id'].toString(),
              name: (user['full_name'] as String?) ?? 'Kassir',
              pin: _pin,
              role: (user['role'] as String?) ?? 'cashier',
            );
            await DatabaseService.instance.cacheCashier(cashier);
            unawaited(
              Future.wait([
                ApiService.instance.fetchTables(),
                ApiService.instance.fetchBarItems(),
              ]).then((res) {
                DatabaseService.instance.syncCatalogFromServer(
                  tablesJson: res[0],
                  barJson: res[1],
                );
              }).catchError((_) {}),
            );
          }
        } on TimeoutException {
          cashier = await DatabaseService.instance.authenticateByPin(_pin);
          if (cashier != null) ApiService.instance.rememberPinCredentials(_clubCode, _pin);
        } on SocketException {
          cashier = await DatabaseService.instance.authenticateByPin(_pin);
          if (cashier != null) ApiService.instance.rememberPinCredentials(_clubCode, _pin);
        } catch (e) {
          // Server PINni rad etdi (noto'g'ri PIN, bloklangan yoki o'zgartirilgan) -> eski keshni o'chiramiz
          await DatabaseService.instance.deleteCashierByPin(_pin);
          apiError = e.toString().replaceFirst('Exception: ', '');
        }
      } else {
        // 2. Oflayn rejim: avval serverdan olingan lokal keshdan tekshiramiz
        cashier = await DatabaseService.instance.authenticateByPin(_pin);
        if (cashier != null) {
          ApiService.instance.rememberPinCredentials(_clubCode, _pin);
        } else {
          final hasCached = await DatabaseService.instance.hasAnyCashier();
          if (!hasCached) {
            apiError = _lang == 'UZ'
                ? 'Birinchi marta kirish uchun internet kerak (xodimlar bazadan yuklanadi)'
                : 'Для первого входа нужен интернет (сотрудники загружаются с сервера)';
          }
        }
      }

      if (!mounted) return;
      if (cashier != null) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => DashboardScreen(cashier: cashier!, lang: _lang),
          ),
        );
      } else {
        setState(() {
          _isAuthenticating = false;
          _pin = '';
          _error = apiError ??
              (_lang == 'UZ' ? 'PIN-kod noto\'g\'ri' : 'Неверный PIN-код');
        });
      }
    }
  }

  void _onBackspace() {
    if (_pin.isEmpty || _isAuthenticating) return;
    setState(() {
      _pin = _pin.substring(0, _pin.length - 1);
      _error = null;
    });
  }

  void _onClear() {
    if (_isAuthenticating) return;
    setState(() {
      _pin = '';
      _error = null;
    });
  }

  Future<void> _changeClubDialog() async {
    _clubCtrl.text = _clubCode;
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0C1511),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFF1A2922)),
        ),
        title: Text(_lang == 'UZ' ? 'Klub ID ni kiriting' : 'Введите ID клуба'),
        content: TextField(
          controller: _clubCtrl,
          keyboardType: TextInputType.number,
          maxLength: 5,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 20, letterSpacing: 6, fontWeight: FontWeight.bold),
          decoration: const InputDecoration(
            counterText: '',
            hintText: '48770',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(_lang == 'UZ' ? 'Bekor' : 'Отмена'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF10B981), foregroundColor: Colors.black),
            onPressed: () => Navigator.pop(ctx, _clubCtrl.text.trim()),
            child: Text(_lang == 'UZ' ? 'Saqlash' : 'Сохранить', style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
    if (res != null && res.isNotEmpty) {
      final name = res == '48770' ? 'Samar Biliard' : 'Klub #$res';
      setState(() {
        _clubCode = res;
        _clubName = name;
        _pin = '';
        _error = null;
      });
      DatabaseService.instance.saveSetting('club_code', res);
      DatabaseService.instance.saveSetting('club_name', name);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF070D0A),
      body: KeyboardListener(
        focusNode: FocusNode()..requestFocus(),
        autofocus: true,
        onKeyEvent: (event) {
          if (event is KeyDownEvent) {
            final key = event.logicalKey;
            if (key == LogicalKeyboardKey.backspace) {
              _onBackspace();
            } else if (key == LogicalKeyboardKey.escape) {
              _onClear();
            } else if (event.character != null &&
                RegExp(r'^[0-9]$').hasMatch(event.character!)) {
              _onDigit(event.character!);
            }
          }
        },
        child: Container(
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              center: Alignment.center,
              radius: 1.2,
              colors: [
                Color(0xFF0D2217),
                Color(0xFF070D0A),
              ],
            ),
          ),
          child: Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.all(MediaQuery.of(context).size.width < 760 ? 12 : 16),
              child: LayoutBuilder(
                builder: (ctx, _) {
                  final isMobile = MediaQuery.of(ctx).size.width < 760;
                  final langSwitcher = Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: const Color(0xFF111D18),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFF1E2E26)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _LangBtn(
                          label: "O'Z",
                          active: _lang == 'UZ',
                          onTap: () => setState(() => _lang = 'UZ'),
                        ),
                        _LangBtn(
                          label: 'РУ',
                          active: _lang == 'RU',
                          onTap: () => setState(() => _lang = 'RU'),
                        ),
                      ],
                    ),
                  );
                  final mobileHeader = Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    decoration: const BoxDecoration(
                      gradient: RadialGradient(
                        center: Alignment(-0.5, -0.5),
                        radius: 1.1,
                        colors: [
                          Color(0xFF11291D),
                          Color(0xFF0C1511),
                        ],
                      ),
                      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.45), width: 1.5),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Image.asset('assets/images/logo.jpg', fit: BoxFit.cover),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              RichText(
                                text: const TextSpan(
                                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                                  children: [
                                    TextSpan(text: 'SAMR ', style: TextStyle(color: Colors.white)),
                                    TextSpan(text: 'Biliard', style: TextStyle(color: Color(0xFF10B981))),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 2),
                              InkWell(
                                onTap: _changeClubDialog,
                                borderRadius: BorderRadius.circular(6),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.circle, size: 7, color: Color(0xFF10B981)),
                                    const SizedBox(width: 5),
                                    Flexible(
                                      child: Text(
                                        '$_clubName • #$_clubCode',
                                        style: const TextStyle(fontSize: 11.5, color: Color(0xFF9BB0A5), fontWeight: FontWeight.w500),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    const Icon(Icons.keyboard_arrow_down_rounded, size: 15, color: Color(0xFF10B981)),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        langSwitcher,
                      ],
                    ),
                  );
                  final leftBrand = Container(
                        padding: const EdgeInsets.all(36),
                        decoration: const BoxDecoration(
                          gradient: RadialGradient(
                            center: Alignment(0, -0.35),
                            radius: 0.85,
                            colors: [
                              Color(0xFF11291D),
                              Color(0xFF0C1511),
                            ],
                          ),
                          borderRadius: BorderRadius.horizontal(left: Radius.circular(20)),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Spacer(),
                            Container(
                              width: 72,
                              height: 72,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.45), width: 1.5),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Image.asset('assets/images/logo.jpg', fit: BoxFit.cover),
                            ),
                            const SizedBox(height: 18),
                            RichText(
                              text: const TextSpan(
                                style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold),
                                children: [
                                  TextSpan(text: 'SAMR ', style: TextStyle(color: Colors.white)),
                                  TextSpan(text: 'Biliard', style: TextStyle(color: Color(0xFF10B981))),
                                ],
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              _lang == 'UZ'
                                  ? 'Smart Avtomatlashtirish — Mukammal Rivojlanish'
                                  : 'Умная автоматизация — Совершенное развитие',
                              style: const TextStyle(color: Color(0xFF8FA399), fontSize: 13),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 36),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                              decoration: BoxDecoration(
                                color: const Color(0xFF111D18),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: const Color(0xFF1E2E26)),
                              ),
                              child: Wrap(
                                crossAxisAlignment: WrapCrossAlignment.center,
                                alignment: WrapAlignment.center,
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  const Icon(Icons.circle, size: 8, color: Color(0xFF10B981)),
                                  Text(
                                    '$_clubName ',
                                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: Colors.white),
                                  ),
                                  Text(
                                    '• #$_clubCode',
                                    style: const TextStyle(fontSize: 13, color: Color(0xFF10B981), fontWeight: FontWeight.w600),
                                  ),
                                  InkWell(
                                    onTap: _changeClubDialog,
                                    child: Text(
                                      _lang == 'UZ' ? 'Boshqa klub ▾' : 'Другой клуб ▾',
                                      style: const TextStyle(fontSize: 12, color: Color(0xFF8FA399)),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (isMobile) const SizedBox(height: 12) else const Spacer(),
                            const Text(
                              'SAMR BILIARD AUTOMATION OS • DESKTOP CASHIER V1.1.0',
                              style: TextStyle(
                                fontSize: 10,
                                letterSpacing: 0.8,
                                color: Color(0xFF566B61),
                              ),
                            ),
                          ],
                        ),
                      );
                    final rightAuth = SingleChildScrollView(
                        padding: EdgeInsets.symmetric(horizontal: isMobile ? 16 : 28, vertical: isMobile ? 16 : 20),
                        child: Column(
                          children: [
                            if (!isMobile) ...[
                              Align(
                                alignment: Alignment.centerRight,
                                child: langSwitcher,
                              ),
                              const SizedBox(height: 16),
                            ],
                            Text(
                              _lang == 'UZ' ? 'PIN-kodni kiriting' : 'Введите PIN-код',
                              style: TextStyle(fontSize: isMobile ? 18 : 20, fontWeight: FontWeight.bold, color: Colors.white),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _lang == 'UZ'
                                  ? 'Tizimga kirish uchun 4 xonali PIN kodingizni kiriting'
                                  : 'Введите ваш 4-значный PIN-код для входа',
                              style: const TextStyle(color: Color(0xFF8FA399), fontSize: 12),
                              textAlign: TextAlign.center,
                            ),
                            SizedBox(height: isMobile ? 14 : 20),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: List.generate(4, (i) {
                                final filled = i < _pin.length;
                                return Container(
                                  margin: const EdgeInsets.symmetric(horizontal: 7),
                                  width: 12,
                                  height: 12,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: filled ? const Color(0xFF10B981) : Colors.transparent,
                                    border: Border.all(
                                      color: filled ? const Color(0xFF10B981) : const Color(0xFF2A3F35),
                                      width: 1.5,
                                    ),
                                  ),
                                );
                              }),
                            ),
                            const SizedBox(height: 10),
                            SizedBox(
                              height: 18,
                              child: _isAuthenticating
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF10B981)),
                                    )
                                  : _error != null
                                      ? Text(
                                          _error!,
                                          style: const TextStyle(color: Color(0xFFEF4444), fontSize: 12),
                                        )
                                      : const SizedBox.shrink(),
                            ),
                            const SizedBox(height: 10),
                            // 3x4 Numpad
                            SizedBox(
                              width: 288,
                              child: Wrap(
                                spacing: 12,
                                runSpacing: 12,
                                children: [
                                  for (final d in ['1', '2', '3', '4', '5', '6', '7', '8', '9'])
                                    _PinButton(label: d, onTap: () => _onDigit(d)),
                                  _PinButton(
                                    label: _lang == 'UZ' ? 'Tozalash' : 'Очистить',
                                    isClear: true,
                                    onTap: _onClear,
                                  ),
                                  _PinButton(label: '0', onTap: () => _onDigit('0')),
                                  _PinButton(
                                    icon: Icons.backspace_outlined,
                                    onTap: _onBackspace,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),
                            InkWell(
                              onTap: _showOfertaDialog,
                              child: Text(
                                _lang == 'UZ'
                                    ? 'Kirish orqali Ommaviy oferta shartlariga rozilik bildirasiz'
                                    : 'Входя в систему, вы соглашаетесь с условиями Публичной оферты',
                                style: const TextStyle(
                                  color: Color(0xFF6E8278),
                                  fontSize: 11,
                                  decoration: TextDecoration.underline,
                                  decorationColor: Color(0xFF6E8278),
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ],
                        ),
                      );
                  return Container(
                    width: isMobile ? double.infinity : 860,
                    height: isMobile ? null : 520,
                    constraints: isMobile ? const BoxConstraints(maxWidth: 440) : const BoxConstraints(),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0C1511),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0xFF1A2922)),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.45),
                          blurRadius: 32,
                          offset: const Offset(0, 12),
                        ),
                      ],
                    ),
                    child: isMobile
                        ? Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              mobileHeader,
                              Container(height: 1, color: const Color(0xFF1A2922)),
                              rightAuth,
                            ],
                          )
                        : Row(
                            children: [
                              Expanded(child: leftBrand),
                              Container(width: 1, color: const Color(0xFF1A2922)),
                              Expanded(child: rightAuth),
                            ],
                          ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showOfertaDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0C1511),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFF1A2922)),
        ),
        title: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                _lang == 'UZ'
                    ? '📜 Ommaviy oferta (Foydalanuvchi shartnomasi)'
                    : '📜 Публичная оферта (Пользовательское соглашение)',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close, size: 20),
              onPressed: () => Navigator.pop(ctx),
            ),
          ],
        ),
        content: SizedBox(
          width: 560,
          height: 380,
          child: SingleChildScrollView(
            child: Text(
              _lang == 'UZ'
                  ? '«SAMR Biliard» SaaS avtomatlashtirish tizimidan foydalanish bo\'yicha rasmiy ommaviy oferta\n'
                    'Tahrir sanasi: 2026-yil 20-dekabr · Manzil: samr.uz\n\n'
                    '1. ATAMALAR VA UMUMIY QOIDALAR\n'
                    '1.1. Ushbu Ommaviy oferta «SAMR Biliard» dasturiy majmuasi va Buyurtmachi o\'rtasidagi huquqiy munosabatlarni tartibga soladi.\n'
                    '1.2. 5 xonali Klub ID olinishi va tizimga kirish ushbu Shartnoma shartlarini to\'liq qabul qilish hisoblanadi.\n\n'
                    '2. SHARTNOMA PREDMETI\n'
                    '2.1. Ijrochi Buyurtmachiga stollar taymeri, bar savdosi, qarzdorlar, kassa smenasi va arxiv funksiyalaridan foydalanish huquqini beradi.'
                  : 'Официальная публичная оферта на использование системы автоматизации SaaS «SAMR Biliard»\n'
                    'Дата редакции: 20 декабря 2026 г. · Адрес: samr.uz\n\n'
                    '1. ТЕРМИНЫ И ОБЩИЕ ПОЛОЖЕНИЯ\n'
                    '1.1. Настоящая Публичная оферта регулирует отношения между «SAMR Biliard» и Заказчиком.\n'
                    '1.2. Вход в систему является полным принятием условий настоящего Договора.',
              style: const TextStyle(color: Color(0xFFEEF4F1), fontSize: 13, height: 1.5),
            ),
          ),
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF10B981),
              foregroundColor: Colors.black,
            ),
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              _lang == 'UZ' ? 'Tanishdim va roziman' : 'Ознакомлен и согласен',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }
}

class _LangBtn extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _LangBtn({required this.label, required this.active, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF162B22) : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: active ? FontWeight.bold : FontWeight.w500,
            color: active ? const Color(0xFF10B981) : const Color(0xFF6E8278),
          ),
        ),
      ),
    );
  }
}

class _PinButton extends StatelessWidget {
  final String? label;
  final IconData? icon;
  final bool isClear;
  final VoidCallback onTap;

  const _PinButton({
    this.label,
    this.icon,
    this.isClear = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 88,
      height: 48,
      child: Material(
        color: const Color(0xFF121E19),
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          hoverColor: const Color(0xFF182821),
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFF1E2E26)),
            ),
            child: Center(
              child: label != null
                  ? Text(
                      label!,
                      style: TextStyle(
                        fontSize: isClear ? 12 : 18,
                        fontWeight: FontWeight.w600,
                        color: isClear ? const Color(0xFFD96B6B) : Colors.white,
                      ),
                    )
                  : Icon(icon, size: 18, color: const Color(0xFF8FA399)),
            ),
          ),
        ),
      ),
    );
  }
}
