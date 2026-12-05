import 'dart:convert';
import 'dart:async';
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'dart:io' show Platform; // guarded below for non-web only
import 'package:injectable/injectable.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/base_search_result.dart';
import '../models/stream_event.dart';
import '../services/project_service.dart';

class ApiException implements Exception {
  final String message;
  final int? statusCode;
  ApiException(this.message, {this.statusCode});
  @override
  String toString() => statusCode != null
      ? 'ApiException: $message (Status: $statusCode)'
      : 'ApiException: $message';
}

@singleton
class ApiService {
  // Resolve base URL with priority: dart-define > environment fallback > default.
  // Use --dart-define=API_BASE_URL=https://prod.example.com when building.
  static final String baseUrl = (() {
    // 1) Prefer compile-time define
    final fromDefine =
        const String.fromEnvironment('API_BASE_URL', defaultValue: '').trim();
    if (fromDefine.isNotEmpty) return fromDefine;
    // 2) On web, avoid Platform.environment (unsupported) and default to localhost:3000
    if (kIsWeb) return 'http://localhost:3000';
    // 3) On native, try env var, fallback to localhost
    try {
      return Platform.environment['API_BASE_URL'] ?? 'http://localhost:3000';
    } catch (_) {
      return 'http://localhost:3000';
    }
  })();

  static const int maxRetries = 3;
  static const int timeoutSeconds = 10;
  final http.Client _client;

  ApiService(this._client);

  factory ApiService.create() {
    return ApiService(http.Client());
  }

  void dispose() {
    _client.close();
  }

  Map<String, dynamic> _decodeJsonObject(String raw,
      {Map<String, dynamic>? fallback}) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {
      // Fallback is used to keep UI stable when backend payload is malformed.
    }
    return fallback ?? <String, dynamic>{};
  }

  Future<BaseSearchResult> searchVideos(String query,
      {Map<String, String?>? context}) async {
    int attempts = 0;
    late dynamic lastError;

    // Récupérer uniquement le userId anonyme local
    String? userId;
    try {
      final prefs = await SharedPreferences.getInstance();
      userId = prefs.getString('user_id');
    } catch (_) {}

    while (attempts < maxRetries) {
      try {
        final uri = Uri.parse('$baseUrl/api/search');
        final headers = {
          'Content-Type': 'application/json',
          if (userId != null && userId.isNotEmpty) 'x-user-id': userId,
        };
        final contextPayload = <String, String>{
          for (final e in (context ?? <String, String?>{}).entries)
            if ((e.value ?? '').trim().isNotEmpty) e.key: e.value!.trim(),
        };
        final payload = <String, dynamic>{'query': query};
        if (contextPayload.isNotEmpty) payload['context'] = contextPayload;

        final response = await _client
            .post(uri, headers: headers, body: jsonEncode(payload))
            .timeout(const Duration(seconds: timeoutSeconds));

        final body = _parseResponse(response);
        if (response.statusCode == 200) {
          return BaseSearchResult(
            title: body['title'] ?? '',
            steps: List<String>.from(body['steps'] ?? []),
            videoUrl: body['videoUrl'] ?? '',
            source: body['source'] ?? '',
            summary: body['summary'],
            deliveryPlan: (body['deliveryPlan'] is Map)
                ? Map<String, dynamic>.from(body['deliveryPlan'])
                : null,
            citations: (body['citations'] as List<dynamic>? ?? [])
                .map((e) => Citation.fromMap(e as Map<String, dynamic>))
                .toList(),
            chapters: (body['chapters'] as List<dynamic>? ?? [])
                .map((e) => Chapter.fromMap(e as Map<String, dynamic>))
                .toList(),
            metadata: {
              'timestamp': DateTime.now().toIso8601String(),
              'query': query,
            },
          );
        }

        // Handle specific status codes with user-friendly French messages
        switch (response.statusCode) {
          case 400:
            throw ApiException('Requête invalide', statusCode: 400);
          case 401:
            throw ApiException('Non autorisé', statusCode: 401);
          case 404:
            // Distinguish between "no video found" vs generic not found
            final detail =
                body['detail'] ?? body['error'] ?? 'Contenu introuvable';
            // Backend sends error: "Not found" with detail explanatory text
            throw ApiException(
                detail == 'Not found'
                    ? 'Aucune vidéo trouvée'
                    : detail.toString(),
                statusCode: 404);
          case 429:
            // Rate limit - wait longer before retry
            await Future.delayed(Duration(seconds: attempts + 1));
            attempts++;
            continue;
          default:
            throw ApiException(
                'Erreur serveur: ${body['error'] ?? 'Unknown error'}',
                statusCode: response.statusCode);
        }
      } on TimeoutException {
        lastError = ApiException('Request timeout');
        if (++attempts < maxRetries) {
          await Future.delayed(Duration(seconds: attempts));
          continue;
        }
      } on FormatException catch (e) {
        throw ApiException('Format error: ${e.message}');
      } catch (e) {
        lastError = e is ApiException ? e : ApiException(e.toString());
        if (++attempts < maxRetries) {
          await Future.delayed(Duration(seconds: attempts));
          continue;
        }
      }
    }

    throw lastError ?? ApiException('Unknown error after $maxRetries attempts');
  }

  // Stream search via SSE endpoint. Emits meta/partial/done events.
  Stream<StreamEvent> searchVideosStream(String query,
      {Map<String, String?>? context}) async* {
    final queryParameters = <String, String>{'query': query};
    for (final entry in (context ?? <String, String?>{}).entries) {
      final value = (entry.value ?? '').trim();
      if (value.isNotEmpty) {
        queryParameters[entry.key] = value;
      }
    }
    final uri = Uri.parse('$baseUrl/api/search/stream')
        .replace(queryParameters: queryParameters);
    final request = http.Request('GET', uri);
    final streamed = await _client.send(request);
    if (streamed.statusCode != 200) {
      final body = await streamed.stream.bytesToString();
      throw ApiException('Stream error: HTTP ${streamed.statusCode} $body',
          statusCode: streamed.statusCode);
    }

    // SSE is a text stream with lines; we read as utf8 and parse data: lines.
    // We'll collect lines until a blank line, then parse the JSON after 'data: '.
    final decoder = utf8.decoder.bind(streamed.stream);
    final buffer = StringBuffer();
    await for (final chunk in decoder) {
      buffer.write(chunk);
      var text = buffer.toString();
      int idx;
      // Process complete events separated by double newlines.
      while ((idx = text.indexOf('\n\n')) != -1) {
        final eventBlock = text.substring(0, idx);
        text = text.substring(idx + 2);
        // Extract data lines
        final lines = eventBlock.split('\n');
        final dataLine = lines.firstWhere(
          (l) => l.startsWith('data:'),
          orElse: () => '',
        );
        if (dataLine.isNotEmpty) {
          final jsonStr = dataLine.substring(5).trim();
          final map =
              _decodeJsonObject(jsonStr, fallback: const {'type': 'malformed'});
          if (map['type'] != 'malformed') {
            yield StreamEvent.fromJson(map);
          }
        }
      }
      // Keep leftover in buffer
      buffer
        ..clear()
        ..write(text);
    }
  }

  // Stream refinement of an existing deliverable via SSE endpoint.
  // Sends the original query, the user's follow-up request, and the existing
  // readyToSend doc so Gemini can produce an improved version without
  // re-running the YouTube search.
  Stream<StreamEvent> refineStream(
      String query, String followUp, String existingDoc, String mode) async* {
    final queryParameters = <String, String>{
      'query': query,
      'followUp': followUp,
      'existingDoc':
          existingDoc.substring(0, existingDoc.length.clamp(0, 2000)),
      'mode': mode,
    };
    final uri = Uri.parse('$baseUrl/api/refine/stream')
        .replace(queryParameters: queryParameters);
    final request = http.Request('GET', uri);
    final streamed = await _client.send(request);
    if (streamed.statusCode != 200) {
      final body = await streamed.stream.bytesToString();
      throw ApiException(
          'Refine stream error: HTTP ${streamed.statusCode} $body',
          statusCode: streamed.statusCode);
    }
    final decoder = utf8.decoder.bind(streamed.stream);
    final buffer = StringBuffer();
    await for (final chunk in decoder) {
      buffer.write(chunk);
      var text = buffer.toString();
      int idx;
      while ((idx = text.indexOf('\n\n')) != -1) {
        final eventBlock = text.substring(0, idx);
        text = text.substring(idx + 2);
        final lines = eventBlock.split('\n');
        final dataLine = lines.firstWhere(
          (l) => l.startsWith('data:'),
          orElse: () => '',
        );
        if (dataLine.isNotEmpty) {
          final jsonStr = dataLine.substring(5).trim();
          final map =
              _decodeJsonObject(jsonStr, fallback: const {'type': 'malformed'});
          if (map['type'] != 'malformed') {
            yield StreamEvent.fromJson(map);
          }
        }
      }
      buffer
        ..clear()
        ..write(text);
    }
  }

  // Challenge (Devil's Advocate) stream: critiques an existing deliverable.
  // Returns streaming StreamEvents with partial critique lines.
  Stream<StreamEvent> challengeStream(
      String deliverable, String query, String mode) async* {
    final truncated =
        deliverable.substring(0, deliverable.length.clamp(0, 2000));
    final queryParameters = <String, String>{
      'deliverable': truncated,
      'query': query,
      'mode': mode,
    };
    final uri = Uri.parse('$baseUrl/api/challenge/stream')
        .replace(queryParameters: queryParameters);
    final request = http.Request('GET', uri);
    final streamed = await _client.send(request);
    if (streamed.statusCode != 200) {
      await streamed.stream.bytesToString();
      throw ApiException('Challenge stream error: HTTP ${streamed.statusCode}',
          statusCode: streamed.statusCode);
    }
    final decoder = utf8.decoder.bind(streamed.stream);
    final buffer = StringBuffer();
    await for (final chunk in decoder) {
      buffer.write(chunk);
      var text = buffer.toString();
      int idx;
      while ((idx = text.indexOf('\n\n')) != -1) {
        final eventBlock = text.substring(0, idx);
        text = text.substring(idx + 2);
        final lines = eventBlock.split('\n');
        final dataLine = lines.firstWhere(
          (l) => l.startsWith('data:'),
          orElse: () => '',
        );
        if (dataLine.isNotEmpty) {
          final jsonStr = dataLine.substring(5).trim();
          if (jsonStr.isNotEmpty) {
            try {
              final map = jsonDecode(jsonStr);
              if (map is Map<String, dynamic>) yield StreamEvent.fromJson(map);
            } catch (_) {}
          }
        }
      }
      buffer
        ..clear()
        ..write(text);
    }
  }

  // Simple health ping to detect backend availability and meta info.
  Future<Map<String, dynamic>> pingHealth(
      {Duration timeout = const Duration(seconds: 5)}) async {
    final uri = Uri.parse('$baseUrl/health');
    try {
      final resp = await _client.get(uri).timeout(timeout);
      if (resp.statusCode == 200) {
        final map = _decodeJsonObject(resp.body,
            fallback: {'ok': false, 'parseError': true});
        return map;
      }
      return {'ok': false, 'status': resp.statusCode};
    } on TimeoutException {
      return {'ok': false, 'timeout': true};
    } catch (e) {
      return {'ok': false, 'error': e.toString()};
    }
  }

  // Removed getVideoDetails to simplify API surface; not used by the app.

  /// E1-01: Fetch My Day aggregated data (top 3, blocked, due-today, waiting-for).
  Future<Map<String, dynamic>> getMyDay(String roomId) async {
    final headers = await _myDayHeaders();

    final uri = Uri.parse('$baseUrl/api/rooms/$roomId/my-day');
    try {
      final response = await _client
          .get(
            uri,
            headers: headers,
          )
          .timeout(const Duration(seconds: 8));

      if (response.statusCode == 200) {
        return _decodeJsonObject(response.body);
      } else if (response.statusCode == 403) {
        throw ApiException('Not a member of this room', statusCode: 403);
      } else if (response.statusCode == 404) {
        throw ApiException('Room not found', statusCode: 404);
      } else {
        final error = _decodeJsonObject(response.body);
        throw ApiException(
          error['error'] ?? 'Failed to fetch My Day',
          statusCode: response.statusCode,
        );
      }
    } on TimeoutException {
      throw ApiException('Request timeout');
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException('Error fetching My Day: $e');
    }
  }

  Future<Map<String, String>> _myDayHeaders() async {
    if (ProjectService.currentUserId == null) {
      await ProjectService.init();
    }
    await ProjectService.ensureSession();
    final userId = (ProjectService.currentUserId ?? '').trim();
    final displayName = (ProjectService.currentDisplayName ?? 'User').trim();
    return {
      'Content-Type': 'application/json',
      'x-user-id': userId,
      'x-display-name': displayName.isEmpty ? 'User' : displayName,
      'Authorization': 'Bearer ${ProjectService.sessionToken}',
    };
  }

  Future<List<Map<String, dynamic>>> getNudges(String roomId) async {
    final uri = Uri.parse('$baseUrl/api/rooms/$roomId/nudges');
    final headers = await _myDayHeaders();

    final response = await _client
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 8));

    final body = _decodeJsonObject(response.body);
    if (response.statusCode != 200) {
      throw ApiException(
        body['error'] ?? 'Failed to fetch nudges',
        statusCode: response.statusCode,
      );
    }

    final nudges = body['nudges'];
    if (nudges is! List) return const [];
    return nudges
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<void> dismissNudge(
    String roomId,
    String nudgeId, {
    String reason = '',
  }) async {
    final uri = Uri.parse('$baseUrl/api/rooms/$roomId/nudges/$nudgeId/dismiss');
    final headers = await _myDayHeaders();

    final response = await _client
        .post(
          uri,
          headers: headers,
          body: jsonEncode({'reason': reason}),
        )
        .timeout(const Duration(seconds: 8));

    if (response.statusCode != 200) {
      final body = _decodeJsonObject(response.body);
      throw ApiException(
        body['error'] ?? 'Failed to dismiss nudge',
        statusCode: response.statusCode,
      );
    }
  }

  Future<Map<String, dynamic>> executeTaskAction(
    String roomId,
    String taskId,
    Map<String, dynamic> action,
  ) async {
    final uri = Uri.parse('$baseUrl/api/rooms/$roomId/tasks/$taskId/action');
    final headers = await _myDayHeaders();

    final response = await _client
        .post(uri, headers: headers, body: jsonEncode(action))
        .timeout(const Duration(seconds: 8));

    final body = _decodeJsonObject(response.body);
    if (response.statusCode != 200) {
      throw ApiException(
        body['error'] ?? 'Task action failed',
        statusCode: response.statusCode,
      );
    }

    return body;
  }

  Future<List<Map<String, dynamic>>> getReminders(String roomId) async {
    final uri = Uri.parse('$baseUrl/api/rooms/$roomId/reminders');
    final headers = await _myDayHeaders();

    final response = await _client
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 8));

    final body = _decodeJsonObject(response.body);
    if (response.statusCode != 200) {
      throw ApiException(
        body['error'] ?? 'Failed to fetch reminders',
        statusCode: response.statusCode,
      );
    }

    final reminders = body['reminders'];
    if (reminders is! List) return const [];
    return reminders
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<void> snoozeReminder(
    String roomId,
    String reminderId,
    int snoozeMinutes,
  ) async {
    final uri = Uri.parse(
      '$baseUrl/api/rooms/$roomId/reminders/$reminderId/snooze',
    );
    final headers = await _myDayHeaders();

    final response = await _client
        .post(
          uri,
          headers: headers,
          body: jsonEncode({'snoozeMinutes': snoozeMinutes}),
        )
        .timeout(const Duration(seconds: 8));

    if (response.statusCode != 200) {
      final body = _decodeJsonObject(response.body);
      throw ApiException(
        body['error'] ?? 'Failed to snooze reminder',
        statusCode: response.statusCode,
      );
    }
  }

  Future<Map<String, dynamic>> getInbox(
    String roomId, {
    String? filter,
    String? query,
    String? before,
    int limit = 50,
  }) async {
    final qp = <String, String>{
      'limit': '$limit',
      if ((filter ?? '').trim().isNotEmpty) 'filter': filter!.trim(),
      if ((query ?? '').trim().isNotEmpty) 'q': query!.trim(),
      if ((before ?? '').trim().isNotEmpty) 'before': before!.trim(),
    };
    final uri = Uri.parse('$baseUrl/api/rooms/$roomId/inbox')
        .replace(queryParameters: qp);
    final headers = await _myDayHeaders();

    final response = await _client
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 8));

    final body = _decodeJsonObject(response.body);
    if (response.statusCode != 200) {
      throw ApiException(
        body['error'] ?? 'Failed to fetch inbox',
        statusCode: response.statusCode,
      );
    }

    return body;
  }

  Future<Map<String, dynamic>> convertInboxItem(
    String roomId,
    String itemId, {
    required String sourceType,
    required String title,
    String description = '',
    String ownerId = '',
    String ownerName = '',
    String? dueDate,
  }) async {
    final uri =
        Uri.parse('$baseUrl/api/rooms/$roomId/inbox/$itemId/convert-to-task');
    final headers = await _myDayHeaders();
    headers['Content-Type'] = 'application/json';

    final payload = <String, dynamic>{
      'sourceType': sourceType,
      'title': title,
      if (description.isNotEmpty) 'description': description,
      if (ownerId.isNotEmpty) 'ownerId': ownerId,
      if (ownerName.isNotEmpty) 'ownerName': ownerName,
      if (dueDate != null && dueDate.isNotEmpty) 'dueDate': dueDate,
    };

    final response = await _client
        .post(uri, headers: headers, body: jsonEncode(payload))
        .timeout(const Duration(seconds: 10));

    final body = _decodeJsonObject(response.body);
    if (response.statusCode != 200 && response.statusCode != 201) {
      throw ApiException(
        body['error'] ?? 'Failed to convert item to task',
        statusCode: response.statusCode,
      );
    }

    return body;
  }

  Future<Map<String, dynamic>> snoozeInboxItem(
    String roomId,
    String itemId, {
    required int snoozeMinutes,
    String sourceType = 'unknown',
  }) async {
    final uri = Uri.parse('$baseUrl/api/rooms/$roomId/inbox/$itemId/snooze');
    final headers = await _myDayHeaders();
    headers['Content-Type'] = 'application/json';

    final response = await _client
        .post(uri,
            headers: headers,
            body: jsonEncode(
                {'snoozeMinutes': snoozeMinutes, 'sourceType': sourceType}))
        .timeout(const Duration(seconds: 8));

    final body = _decodeJsonObject(response.body);
    if (response.statusCode != 200) {
      throw ApiException(
        body['error'] ?? 'Failed to snooze item',
        statusCode: response.statusCode,
      );
    }
    return body;
  }

  Future<Map<String, dynamic>> getInboxSlaReport(String roomId) async {
    final uri = Uri.parse('$baseUrl/api/rooms/$roomId/inbox/sla-report');
    final headers = await _myDayHeaders();

    final response = await _client
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 8));

    final body = _decodeJsonObject(response.body);
    if (response.statusCode != 200) {
      throw ApiException(
        body['error'] ?? 'Failed to fetch SLA report',
        statusCode: response.statusCode,
      );
    }
    return body;
  }

  Map<String, dynamic> _parseResponse(http.Response response) {
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
      throw const FormatException('Response is not a JSON object');
    } on FormatException {
      throw ApiException('Réponse invalide du serveur',
          statusCode: response.statusCode);
    }
  }
}
