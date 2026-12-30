import 'dart:convert';
import 'package:http/http.dart' as http;

class ApiHttpException implements Exception {
  final int statusCode;
  final String message;
  const ApiHttpException(this.statusCode, this.message);
  @override
  String toString() => 'ApiHttpException($statusCode): $message';
}

class ApiService {
  ApiService._();
  static final ApiService instance = ApiService._();

  static const String baseUrl = 'https://biliard.samr.uz';
  String? _token;
  String? _lastClubCode;
  String? _lastPin;

  String? get token => _token;
  bool get isAuthenticated => _token != null;

  void rememberPinCredentials(String clubCode, String pin) {
    _lastClubCode = clubCode;
    _lastPin = pin;
  }

  Future<bool> ensureAuthenticated() async {
    if (_token != null) return true;
    if (_lastClubCode == null || _lastPin == null) return false;
    try {
      await loginWithPin(clubCode: _lastClubCode!, pin: _lastPin!);
      return _token != null;
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, dynamic>?> fetchMe() async {
    if (_token == null) return null;
    try {
      final uri = Uri.parse('$baseUrl/api/auth/me');
      final res = await http
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 6));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        return jsonDecode(res.body) as Map<String, dynamic>;
      }
      if (res.statusCode == 401 || res.statusCode == 403) {
        return {'_rejected': true};
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Returns true if token/user is still active on server, false if rejected (401/403),
  /// or null if network/timeout error occurred.
  Future<bool?> checkMeValid() async {
    final me = await fetchMe();
    if (me == null) return null;
    if (me['_rejected'] == true) return false;
    return (me['is_active'] as bool?) ?? true;
  }

  void setToken(String? token) {
    _token = token;
  }

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        if (_token != null) 'Authorization': 'Bearer $_token',
      };

  Future<Map<String, dynamic>> loginWithPin({
    required String clubCode,
    required String pin,
  }) async {
    rememberPinCredentials(clubCode, pin);
    final uri = Uri.parse('$baseUrl/api/auth/pin-login');
    final res = await http
        .post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'club_code': clubCode,
            'pin': pin,
          }),
        )
        .timeout(const Duration(seconds: 8));

    Map<String, dynamic> data;
    try {
      final decoded = jsonDecode(res.body);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Invalid response format');
      }
      data = decoded;
    } on FormatException {
      if (res.statusCode >= 500) {
        throw Exception('Server vaqtincha ishlamayapti (${res.statusCode})');
      }
      throw Exception('Serverdan noto\'g\'ri javob keldi (${res.statusCode})');
    }
    if (res.statusCode >= 200 && res.statusCode < 300) {
      _token = data['access_token'] as String?;
      return data;
    }
    throw Exception(data['detail'] ?? 'Kirishda xatolik');
  }

  Future<http.Response> _getWithAuthRetry(Uri uri) async {
    var res = await http.get(uri, headers: _headers).timeout(const Duration(seconds: 8));
    if (res.statusCode == 401) {
      final ok = await ensureAuthenticated();
      if (ok) {
        res = await http.get(uri, headers: _headers).timeout(const Duration(seconds: 8));
      }
    }
    return res;
  }

  Future<List<dynamic>> fetchTables() async {
    final uri = Uri.parse('$baseUrl/api/tables');
    final res = await _getWithAuthRetry(uri);
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return jsonDecode(res.body) as List<dynamic>;
    }
    throw Exception('Stollarni yuklashda xatolik (${res.statusCode})');
  }

  Future<List<dynamic>> fetchBarCategories() async {
    final uri = Uri.parse('$baseUrl/api/bar/categories');
    final res = await http
        .get(uri, headers: _headers)
        .timeout(const Duration(seconds: 8));
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return jsonDecode(res.body) as List<dynamic>;
    }
    return [];
  }

  Future<List<dynamic>> fetchArchiveDebtPayments() async {
    final uri = Uri.parse('$baseUrl/api/archive/debt-payments');
    final res = await http
        .get(uri, headers: _headers)
        .timeout(const Duration(seconds: 8));
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return jsonDecode(res.body) as List<dynamic>;
    }
    return [];
  }

  Future<List<dynamic>> fetchBarItems() async {
    final uri = Uri.parse('$baseUrl/api/bar/items');
    final res = await _getWithAuthRetry(uri);
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return jsonDecode(res.body) as List<dynamic>;
    }
    throw Exception('Bar menyusini yuklashda xatolik (${res.statusCode})');
  }

  Future<List<dynamic>> fetchReservations() async {
    final uri = Uri.parse('$baseUrl/api/reservations');
    final res = await _getWithAuthRetry(uri);
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return jsonDecode(res.body) as List<dynamic>;
    }
    return [];
  }

  Future<List<dynamic>> fetchDebtors() async {
    final uri = Uri.parse('$baseUrl/api/debtors?only_unpaid=true');
    final res = await _getWithAuthRetry(uri);
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return jsonDecode(res.body) as List<dynamic>;
    }
    return [];
  }

  Future<List<dynamic>> fetchArchiveSessions() async {
    final uri = Uri.parse('$baseUrl/api/archive/sessions');
    final res = await _getWithAuthRetry(uri);
    if (res.statusCode >= 200 && res.statusCode < 300) {
      final decoded = jsonDecode(res.body);
      if (decoded is List<dynamic>) return decoded;
      if (decoded is Map<String, dynamic>) {
        return (decoded['items'] as List<dynamic>?) ??
            (decoded['sessions'] as List<dynamic>?) ??
            [];
      }
    }
    return [];
  }

  Future<void> startTableSession({
    required int tableId,
    String mode = 'open',
    int? targetMinutes,
    String? startedAt,
  }) async {
    final uri = Uri.parse('$baseUrl/api/tables/$tableId/start');
    final res = await http
        .post(
          uri,
          headers: _headers,
          body: jsonEncode({
            'mode': targetMinutes != null ? 'fixed_minutes' : mode,
            if (targetMinutes != null) 'target_minutes': targetMinutes,
            if (startedAt != null) 'started_at': startedAt,
          }),
        )
        .timeout(const Duration(seconds: 8));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ApiHttpException(res.statusCode, 'Stolni ochishda xatolik (${res.statusCode})');
    }
  }

  Future<void> stopTableSession({
    required int tableId,
    required String paymentMethod,
    String? endedAt,
    String? debtorName,
    String? debtorPhone,
  }) async {
    final uri = Uri.parse('$baseUrl/api/tables/$tableId/stop');
    final res = await http
        .post(
          uri,
          headers: _headers,
          body: jsonEncode({
            'payment_method': paymentMethod,
            if (endedAt != null) 'ended_at': endedAt,
            if (debtorName != null && debtorName.isNotEmpty) 'debtor_name': debtorName,
            if (debtorPhone != null && debtorPhone.isNotEmpty) 'debtor_phone': debtorPhone,
          }),
        )
        .timeout(const Duration(seconds: 8));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ApiHttpException(res.statusCode, 'Stolni yopishda xatolik (${res.statusCode})');
    }
  }

  Future<void> cancelTableSession({required int tableId}) async {
    final uri = Uri.parse('$baseUrl/api/tables/$tableId/cancel');
    final res = await http
        .post(uri, headers: _headers, body: jsonEncode({}))
        .timeout(const Duration(seconds: 8));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ApiHttpException(res.statusCode, 'O\'yinni bekor qilishda xatolik (${res.statusCode})');
    }
  }

  Future<void> updateBarItemBarcode({
    required String itemId,
    required String barcode,
  }) async {
    final uri = Uri.parse('$baseUrl/api/bar/items/$itemId/barcode');
    final res = await http
        .patch(
          uri,
          headers: _headers,
          body: jsonEncode({
            'barcode': barcode.trim().isEmpty ? null : barcode.trim(),
          }),
        )
        .timeout(const Duration(seconds: 6));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ApiHttpException(res.statusCode, 'Shtrix-kodni saqlashda xatolik (${res.statusCode})');
    }
  }

  Future<void> sellBarItems({
    required List<Map<String, dynamic>> items,
    required String paymentMethod,
    String? debtorName,
    String? debtorPhone,
  }) async {
    final uri = Uri.parse('$baseUrl/api/bar/sell');
    final res = await http
        .post(
          uri,
          headers: _headers,
          body: jsonEncode({
            'items': items,
            'payment_method': paymentMethod,
            if (debtorName != null && debtorName.isNotEmpty) 'debtor_name': debtorName,
            if (debtorPhone != null && debtorPhone.isNotEmpty) 'debtor_phone': debtorPhone,
          }),
        )
        .timeout(const Duration(seconds: 8));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ApiHttpException(res.statusCode, 'Bar savdosida xatolik (${res.statusCode})');
    }
  }

  Future<void> createReservation({
    required int tableId,
    required String customerName,
    required String customerPhone,
    required String reservedFor,
    int durationMinutes = 60,
    double prepayment = 0,
  }) async {
    final uri = Uri.parse('$baseUrl/api/reservations');
    final res = await http
        .post(
          uri,
          headers: _headers,
          body: jsonEncode({
            'table_id': tableId,
            'customer_name': customerName,
            'phone': customerPhone,
            'reserved_for': reservedFor,
            'duration_minutes': durationMinutes,
            'prepayment': prepayment,
          }),
        )
        .timeout(const Duration(seconds: 8));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ApiHttpException(res.statusCode, 'Bron yaratishda xatolik (${res.statusCode})');
    }
  }

  Future<void> createDebtor({
    required String customerName,
    String customerPhone = '',
    required int amount,
    String? notes,
  }) async {
    final uri = Uri.parse('$baseUrl/api/debtors');
    final res = await http
        .post(
          uri,
          headers: _headers,
          body: jsonEncode({
            'full_name': customerName,
            'phone': customerPhone.isEmpty ? '-' : customerPhone,
            'amount': amount,
            if (notes != null && notes.isNotEmpty) 'notes': notes,
          }),
        )
        .timeout(const Duration(seconds: 8));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ApiHttpException(res.statusCode, 'Qarzdor qo\'shishda xatolik (${res.statusCode})');
    }
  }

  Future<void> transferTableSession({
    required int tableId,
    required int targetTableId,
  }) async {
    final uri = Uri.parse('$baseUrl/api/tables/$tableId/transfer');
    final res = await http
        .post(
          uri,
          headers: _headers,
          body: jsonEncode({'target_table_id': targetTableId}),
        )
        .timeout(const Duration(seconds: 8));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ApiHttpException(res.statusCode, 'Stolni ko\'chirishda xatolik (${res.statusCode})');
    }
  }

  Future<void> closeShift({required int actualCash}) async {
    final uri = Uri.parse('$baseUrl/api/shifts/close');
    final res = await http
        .post(
          uri,
          headers: _headers,
          body: jsonEncode({'actual_cash': actualCash}),
        )
        .timeout(const Duration(seconds: 8));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ApiHttpException(res.statusCode, 'Smenani yopishda xatolik (${res.statusCode})');
    }
  }

  Future<void> openShift({int openingCash = 0}) async {
    final uri = Uri.parse('$baseUrl/api/shifts/open');
    final res = await http
        .post(
          uri,
          headers: _headers,
          body: jsonEncode({'opening_cash': openingCash}),
        )
        .timeout(const Duration(seconds: 8));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ApiHttpException(res.statusCode, 'Smena ochishda xatolik (${res.statusCode})');
    }
  }

  Future<void> addShiftExpense({
    required String reason,
    required int amount,
  }) async {
    final uri = Uri.parse('$baseUrl/api/shifts/expenses');
    final res = await http
        .post(
          uri,
          headers: _headers,
          body: jsonEncode({'reason': reason, 'amount': amount}),
        )
        .timeout(const Duration(seconds: 8));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ApiHttpException(res.statusCode, 'Xarajat yozishda xatolik (${res.statusCode})');
    }
  }

  Future<void> addTableBarOrder({
    required int tableId,
    required int barItemId,
    int quantity = 1,
  }) async {
    final uri = Uri.parse('$baseUrl/api/tables/$tableId/bar');
    final res = await http
        .post(
          uri,
          headers: _headers,
          body: jsonEncode({'bar_item_id': barItemId, 'quantity': quantity}),
        )
        .timeout(const Duration(seconds: 8));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ApiHttpException(res.statusCode, 'Stolga bar qo\'shishda xatolik (${res.statusCode})');
    }
  }

  Future<List<dynamic>> addTableLoss({
    required int tableId,
    required String player,
  }) async {
    final uri = Uri.parse('$baseUrl/api/tables/$tableId/losses');
    final res = await http
        .post(
          uri,
          headers: _headers,
          body: jsonEncode({'player': player}),
        )
        .timeout(const Duration(seconds: 8));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ApiHttpException(res.statusCode, 'Partiya yozishda xatolik (${res.statusCode})');
    }
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    return (data['losses'] as List<dynamic>?) ?? [];
  }

  Future<List<dynamic>> removeTableLoss({
    required int tableId,
    required int index,
  }) async {
    final uri = Uri.parse('$baseUrl/api/tables/$tableId/losses/$index');
    final res = await http
        .delete(uri, headers: _headers)
        .timeout(const Duration(seconds: 8));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ApiHttpException(res.statusCode, 'Partiyani o\'chirishda xatolik (${res.statusCode})');
    }
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    return (data['losses'] as List<dynamic>?) ?? [];
  }

  Future<void> payDebtor({
    required int debtorId,
    required int amount,
    String paymentMethod = 'cash',
    String? notes,
  }) async {
    final uri = Uri.parse('$baseUrl/api/debtors/$debtorId/pay');
    final res = await http
        .post(
          uri,
          headers: _headers,
          body: jsonEncode({
            'amount': amount,
            'payment_method': paymentMethod,
            if (notes != null && notes.isNotEmpty) 'notes': notes,
          }),
        )
        .timeout(const Duration(seconds: 8));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ApiHttpException(res.statusCode, 'Qarz to\'lashda xatolik (${res.statusCode})');
    }
  }

  Future<void> updateReservationStatus({
    required int reservationId,
    required String status,
  }) async {
    final uri = Uri.parse('$baseUrl/api/reservations/$reservationId/status');
    final res = await http
        .patch(
          uri,
          headers: _headers,
          body: jsonEncode({'status': status}),
        )
        .timeout(const Duration(seconds: 8));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Bron holatini yangilashda xatolik (${res.statusCode})');
    }
  }

  Future<List<dynamic>> fetchDebtorTransactions(int debtorId) async {
    final uri = Uri.parse('$baseUrl/api/debtors/$debtorId/transactions');
    final res = await http
        .get(uri, headers: _headers)
        .timeout(const Duration(seconds: 8));
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return jsonDecode(res.body) as List<dynamic>;
    }
    return [];
  }

  Future<void> sendDebtorsTelegramSummary() async {
    final uri = Uri.parse('$baseUrl/api/debtors/send-telegram-summary');
    await http.post(uri, headers: _headers).timeout(const Duration(seconds: 8));
  }

  Future<Map<String, dynamic>?> fetchAppVersion() async {
    try {
      final uri = Uri.parse('$baseUrl/api/app/version');
      final res = await http.get(uri).timeout(const Duration(seconds: 5));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        return jsonDecode(res.body) as Map<String, dynamic>;
      }
    } catch (_) {}
    return null;
  }

  Future<List<Map<String, dynamic>>> fetchAppReleases() async {
    try {
      final uri = Uri.parse('$baseUrl/api/app/releases');
      final res = await http.get(uri).timeout(const Duration(seconds: 6));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final raw = jsonDecode(res.body) as List<dynamic>;
        return raw.map((e) => e as Map<String, dynamic>).toList();
      }
    } catch (_) {}
    return [];
  }
}
