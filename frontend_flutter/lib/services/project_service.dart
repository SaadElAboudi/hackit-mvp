import 'dart:math';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'api/api_service.dart';
import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Manages the stable per-device identity and display name.
class ProjectService {
  static const _userIdKey = 'hackit:v1:userId';
  static const _displayNameKey = 'hackit:v1:displayName';

  static String? _userId;
  static String? _displayName;
  static String? _sessionToken;
  static Future<void>? _sessionFuture;
  static String? get sessionToken => _sessionToken;

  static String? get currentUserId => _userId;
  static String? get currentDisplayName => _displayName;

  /// True once the user has set a display name.
  static bool get isOnboarded =>
      _displayName != null && _displayName!.isNotEmpty;

  static Future<void> init() async {
    if (_userId != null) return;
    final prefs = GetIt.instance<SharedPreferences>();
    var id = prefs.getString(_userIdKey);
    if (id == null) {
      final ts = DateTime.now().millisecondsSinceEpoch;
      final salt = _randomSalt(6);
      id = 'u_${ts}_$salt';
      await prefs.setString(_userIdKey, id);
    }
    _userId = id;
    _displayName = prefs.getString(_displayNameKey);
    _sessionToken = prefs.getString('hackit:v2:session');
  }

  /// Serialize session creation so simultaneous API/WS calls share one identity.
  static Future<void> ensureSession() {
    if (_sessionToken != null) {
      try {
        final segment = base64Url.normalize(_sessionToken!.split('.')[1]);
        final payload = jsonDecode(utf8.decode(base64Url.decode(segment))) as Map<String, dynamic>;
        final expiry = (payload['exp'] as num).toInt() * 1000;
        if (expiry > DateTime.now().add(const Duration(days: 1)).millisecondsSinceEpoch) return Future.value();
      } catch (_) {
        // Ask the server to validate malformed or expired credentials. Never claim a legacy user id.
      }
    }
    return _sessionFuture ??= _createSession().whenComplete(() {
      _sessionFuture = null;
    });
  }

  static Future<void> _createSession() async {
    if (_userId == null) await init();
    final response = await http.post(
      Uri.parse('${ApiService.staticBaseUrl}/api/session'),
      headers: {'Content-Type': 'application/json', if (_sessionToken != null) 'Authorization': 'Bearer $_sessionToken'},
      body: '{}',
    ).timeout(const Duration(seconds: 60));
    if (response.statusCode != 200) {
      throw Exception(response.statusCode == 401 ? 'Votre session a expiré. Demandez au responsable du salon une nouvelle invitation avant de réinitialiser votre session.' : 'Connexion impossible. Réessayez dans quelques instants.');
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final token = data['token'] as String;
    final id = data['userId'] as String;
    final prefs = GetIt.instance<SharedPreferences>();
    await prefs.setString('hackit:v2:session', token);
    await prefs.setString(_userIdKey, id);
    _sessionToken = token;
    _userId = id;
  }

  static Future<void> setDisplayName(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    final prefs = GetIt.instance<SharedPreferences>();
    _displayName = trimmed;
    await prefs.setString(_displayNameKey, trimmed);
  }

  static String _randomSalt(int length) {
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final rand = Random.secure();
    return List.generate(length, (_) => chars[rand.nextInt(chars.length)])
        .join();
  }
}
