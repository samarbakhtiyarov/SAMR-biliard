import 'dart:convert';
import 'package:http/http.dart' as http;

class ApiService {
  ApiService._();
  static final ApiService instance = ApiService._();

  static const String baseUrl = 'https://biliard.samr.uz';
  String? _token;

  String? get token => _token;
  bool get isAuthenticated => _token != null;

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

  Future<List<dynamic>> fetchTables() async {
    final uri = Uri.parse('$baseUrl/api/tables');
    final res = await http
        .get(uri, headers: _headers)
        .timeout(const Duration(seconds: 8));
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

  Future<List<dynamic>> fetchBarItems() async {
    final uri = Uri.parse('$baseUrl/api/bar/items');
    final res = await http
        .get(uri, headers: _headers)
        .timeout(const Duration(seconds: 8));
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return jsonDecode(res.body) as List<dynamic>;
    }
    throw Exception('Bar menyusini yuklashda xatolik (${res.statusCode})');
  }

  Future<List<dynamic>> fetchReservations() async {
    final uri = Uri.parse('$baseUrl/api/reservations');
    final res = await http
        .get(uri, headers: _headers)
        .timeout(const Duration(seconds: 8));
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return jsonDecode(res.body) as List<dynamic>;
    }
    return [];
  }

  Future<List<dynamic>> fetchDebtors() async {
    final uri = Uri.parse('$baseUrl/api/debtors?only_unpaid=true');
    final res = await http
        .get(uri, headers: _headers)
        .timeout(const Duration(seconds: 8));
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return jsonDecode(res.body) as List<dynamic>;
    }
    return [];
  }

  Future<List<dynamic>> fetchArchiveSessions() async {
    final uri = Uri.parse('$baseUrl/api/archive/sessions');
    final res = await http
        .get(uri, headers: _headers)
        .timeout(const Duration(seconds: 8));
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
  }) async {
    final uri = Uri.parse('$baseUrl/api/tables/$tableId/start');
    final res = await http
        .post(
          uri,
          headers: _headers,
          body: jsonEncode({
            'mode': targetMinutes != null ? 'fixed' : mode,
            if (targetMinutes != null) 'target_minutes': targetMinutes,
          }),
        )
        .timeout(const Duration(seconds: 8));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Stolni ochishda xatolik (${res.statusCode})');
    }
  }

  Future<void> stopTableSession({
    required int tableId,
    required String paymentMethod,
  }) async {
    final uri = Uri.parse('$baseUrl/api/tables/$tableId/stop');
    final res = await http
        .post(
          uri,
          headers: _headers,
          body: jsonEncode({'payment_method': paymentMethod}),
        )
        .timeout(const Duration(seconds: 8));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Stolni yopishda xatolik (${res.statusCode})');
    }
  }

  Future<void> sellBarItems({
    required List<Map<String, dynamic>> items,
    required String paymentMethod,
  }) async {
    final uri = Uri.parse('$baseUrl/api/bar/sell');
    final res = await http
        .post(
          uri,
          headers: _headers,
          body: jsonEncode({
            'items': items,
            'payment_method': paymentMethod,
          }),
        )
        .timeout(const Duration(seconds: 8));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Bar savdosida xatolik (${res.statusCode})');
    }
  }

  Future<void> createReservation({
    required int tableId,
    required String customerName,
    required String customerPhone,
    required String reservedFor,
  }) async {
    final uri = Uri.parse('$baseUrl/api/reservations');
    final res = await http
        .post(
          uri,
          headers: _headers,
          body: jsonEncode({
            'table_id': tableId,
            'customer_name': customerName,
            'customer_phone': customerPhone,
            'reserved_for': reservedFor,
          }),
        )
        .timeout(const Duration(seconds: 8));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Bron yaratishda xatolik (${res.statusCode})');
    }
  }

  Future<void> createDebtor({
    required String customerName,
    String customerPhone = '',
    required int amount,
  }) async {
    final uri = Uri.parse('$baseUrl/api/debtors');
    final res = await http
        .post(
          uri,
          headers: _headers,
          body: jsonEncode({
            'customer_name': customerName,
            'customer_phone': customerPhone,
            'amount': amount,
          }),
        )
        .timeout(const Duration(seconds: 8));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Qarzdor qo\'shishda xatolik (${res.statusCode})');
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
      throw Exception('Stolni ko\'chirishda xatolik (${res.statusCode})');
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
      throw Exception('Smenani yopishda xatolik (${res.statusCode})');
    }
  }

  Future<void> openShift({int openingCash = 0}) async {
    final uri = Uri.parse('$baseUrl/api/shifts/open');
    await http
        .post(
          uri,
          headers: _headers,
          body: jsonEncode({'opening_cash': openingCash}),
        )
        .timeout(const Duration(seconds: 8));
  }

  Future<void> addShiftExpense({
    required String reason,
    required int amount,
  }) async {
    final uri = Uri.parse('$baseUrl/api/shifts/expenses');
    await http
        .post(
          uri,
          headers: _headers,
          body: jsonEncode({'reason': reason, 'amount': amount}),
        )
        .timeout(const Duration(seconds: 8));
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
      throw Exception('Stolga bar qo\'shishda xatolik (${res.statusCode})');
    }
  }

  Future<void> payDebtor({required int debtorId, required int amount}) async {
    final uri = Uri.parse('$baseUrl/api/debtors/$debtorId/pay');
    final res = await http
        .post(
          uri,
          headers: _headers,
          body: jsonEncode({'amount': amount}),
        )
        .timeout(const Duration(seconds: 8));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Qarz to\'lashda xatolik (${res.statusCode})');
    }
  }
}
