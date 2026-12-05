import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/room.dart';
import '../services/analytics_manager.dart';
import '../services/room_service.dart';
import '../services/project_service.dart' show ProjectService;

const _tag = '[RoomProvider]';

/// State management for the Salons (Rooms) feature.
class RoomProvider extends ChangeNotifier {
  final RoomService _svc;
  final Future<void> Function({
    required String outcome,
    required String ratingLabel,
    required bool hasReason,
    required String surface,
  }) _logFeedbackSignal;
  final Set<String> _feedbackFailedMessageIds = <String>{};
  Future<bool>? _ensureRoomFuture;
  Future<void>? _loadRoomsFuture;
  bool _disposed = false;

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  int _roomLoadToken = 0;

  RoomProvider({
    RoomService? service,
    Future<void> Function({
      required String outcome,
      required String ratingLabel,
      required bool hasReason,
      required String surface,
    })? logFeedbackSignal,
  })  : _svc = service ?? roomService,
        _logFeedbackSignal =
            logFeedbackSignal ?? AnalyticsManager().logFeedbackSignal;

  // ── Rooms list ────────────────────────────────────────────────────────────────

  List<Room> rooms = [];
  bool loadingRooms = false;
  String? roomsError;

  // ── Domain templates ──────────────────────────────────────────────────────────

  List<DomainTemplate> templates = [];
  bool loadingTemplates = false;
  List<DomainTemplateStats> templateStats = [];
  DomainTemplateInsights? templateInsights;
  int templateStatsSinceDays = 30;
  String templateStatsGroupBy = 'template';
  bool loadingTemplateStats = false;
  ProductKpiDashboard? productKpiDashboard;
  int productKpiSinceDays = 30;
  bool loadingProductKpiDashboard = false;

  Future<void> loadTemplates() async {
    if (templates.isNotEmpty) return; // already cached
    loadingTemplates = true;
    notifyListeners();
    try {
      templates = await _svc.fetchTemplates();
    } catch (_) {
      // non-fatal — templates optional
    } finally {
      loadingTemplates = false;
      notifyListeners();
    }
  }

  Future<void> loadTemplateStats({
    bool force = false,
    int? sinceDays,
    String? groupBy,
  }) async {
    if (loadingTemplateStats) return;
    if (sinceDays != null) templateStatsSinceDays = sinceDays;
    if (groupBy != null) templateStatsGroupBy = groupBy;
    if (!force && templateStats.isNotEmpty) return;
    loadingTemplateStats = true;
    notifyListeners();
    try {
      final payload = await _svc.fetchTemplateStats(
        sinceDays: templateStatsSinceDays,
        groupBy: templateStatsGroupBy,
      );
      templateStats = payload.stats;
      templateInsights = payload.insights;
      templateStatsGroupBy = payload.groupBy;
    } catch (_) {
      // Non-blocking for channels list view.
    } finally {
      loadingTemplateStats = false;
      notifyListeners();
    }
  }

  Future<void> loadProductKpiDashboard({
    bool force = false,
    int? sinceDays,
  }) async {
    if (loadingProductKpiDashboard) return;
    if (sinceDays != null) {
      productKpiSinceDays = [7, 30, 90].contains(sinceDays) ? sinceDays : 30;
    }
    if (!force && productKpiDashboard != null) return;

    loadingProductKpiDashboard = true;
    notifyListeners();
    try {
      productKpiDashboard = await _svc.fetchProductKpiDashboard(
        sinceDays: productKpiSinceDays,
      );
    } catch (_) {
      // Non-blocking in list view.
    } finally {
      loadingProductKpiDashboard = false;
      notifyListeners();
    }
  }

  Future<void> loadRooms({bool force = false}) {
    if (_loadRoomsFuture != null) return _loadRoomsFuture!;
    if (!force && rooms.isNotEmpty) return Future.value();
    return _loadRoomsFuture = _loadRooms().whenComplete(() {
      _loadRoomsFuture = null;
    });
  }

  Future<void> _loadRooms() async {
    loadingRooms = true;
    roomsError = null;
    notifyListeners();
    try {
      rooms = await _svc.listRooms();
    } catch (e) {
      roomsError = e.toString().replaceFirst('Exception: ', '');
    } finally {
      loadingRooms = false;
      notifyListeners();
    }
  }

  /// Ensures [currentRoom] is available for screens that depend on room context
  /// (Ops Hub, Kanban, etc.).
  ///
  /// Behavior:
  /// - If a room is already active, returns true.
  /// - Otherwise loads rooms and opens the first one.
  /// - If no room exists and [createIfMissing] is true, creates a default room
  ///   and opens it.
  Future<bool> ensureCurrentRoom({bool createIfMissing = false}) {
    final inFlight = _ensureRoomFuture;
    if (inFlight != null) {
      return inFlight;
    }

    final future = _ensureCurrentRoomInternal(createIfMissing: createIfMissing);
    _ensureRoomFuture = future;
    return future.whenComplete(() {
      if (identical(_ensureRoomFuture, future)) {
        _ensureRoomFuture = null;
      }
    });
  }

  Future<bool> _ensureCurrentRoomInternal(
      {bool createIfMissing = false}) async {
    if (currentRoom != null) return true;

    if (rooms.isEmpty) await loadRooms();
    // An unavailable backend must never be treated as an empty workspace.
    if (roomsError != null || _disposed) return false;

    if (currentRoom != null) return true;

    if (rooms.isNotEmpty) {
      await openRoom(rooms.first);
      return currentRoom != null;
    }

    if (!createIfMissing) return false;

    final room = await createRoom(
      name: 'General',
      displayName: ProjectService.currentDisplayName ?? 'Utilisateur',
    );
    if (room == null) return false;

    await openRoom(room);
    return currentRoom != null;
  }

  Future<Room?> createRoom({
    required String name,
    String type = 'group',
    String? displayName,
    String? templateId,
    String? templateVersion,
  }) async {
    try {
      final room = await _svc.createRoom(
        name: name,
        type: type,
        displayName: displayName,
        templateId: templateId,
        templateVersion: templateVersion,
      );
      rooms.insert(0, room);
      notifyListeners();
      return room;
    } catch (e) {
      actionError = _errorMessage(e);
      notifyListeners();
      return null;
    }
  }

  Future<Room?> joinRoomById(String roomId, {String? token}) async {
    try {
      final room = await _svc.joinRoom(roomId, token: token);
      final idx = rooms.indexWhere((r) => r.id == room.id);
      if (idx >= 0) {
        rooms[idx] = room;
      } else {
        rooms.insert(0, room);
      }
      notifyListeners();
      return room;
    } catch (e) {
      actionError = _errorMessage(e);
      notifyListeners();
      return null;
    }
  }

  // ── Current room chat ─────────────────────────────────────────────────────────

  Room? currentRoom;
  List<RoomMessage> messages = [];
  List<RoomArtifact> artifacts = [];
  List<RoomMemory> memoryItems = [];
  List<RoomMission> missions = [];
  List<WorkspaceDecision> decisions = [];
  List<WorkspaceTask> tasks = [];
  List<RoomShareHistoryItem> shareHistory = [];
  DecisionPackResult? decisionPack;
  String decisionPackMode = 'checklist';
  DecisionPackAggregate? decisionPackAggregate;
  DecisionPackReadiness? decisionPackReadiness;
  ExecutionPulse? executionPulse;
  FeedbackDigest? feedbackDigest;
  DecisionPackShareResult? lastDecisionPackShare;
  bool loadingDecisionPack = false;
  bool loadingDecisionPackAggregate = false;
  bool loadingDecisionPackReadiness = false;
  bool loadingExecutionPulse = false;
  bool loadingFeedbackDigest = false;
  RoomIntegrationStatus? slackIntegration;
  RoomIntegrationStatus? notionIntegration;
  bool loadingNotionPages = false;
  bool loadingShareHistory = false;
  bool loadingIntegrations = false;
  bool loadingMessages = false;
  String? messagesError;
  String? actionError;
  String? actionErrorCode;
  String? actionRequestId;
  int? actionRetryAfterSec;
  String? actionContext;

  Future<bool> Function()? _lastActionRetry;
  bool retryingLastAction = false;

  String _errorMessage(Object e) {
    if (e is RoomServiceException) {
      if (e.isRateLimited) {
        final retryPart = e.retryAfterSec != null && e.retryAfterSec! > 0
            ? ' Reessayez dans ${e.retryAfterSec}s.'
            : ' Reessayez dans quelques secondes.';
        return 'Trop de requetes.$retryPart';
      }
      if (e.code == 'BAD_REQUEST') {
        return e.message;
      }
      if (e.isRetryable) {
        return 'Service temporairement indisponible. Reessayez.';
      }
      return e.message;
    }
    return e.toString().replaceFirst('Exception: ', '');
  }

  void _setActionError(
    Object e, {
    String? context,
    Future<bool> Function()? retry,
  }) {
    actionError = _errorMessage(e);
    actionContext = context;
    if (e is RoomServiceException) {
      actionErrorCode = e.code;
      actionRequestId = e.requestId;
      actionRetryAfterSec = e.retryAfterSec;
    } else {
      actionErrorCode = null;
      actionRequestId = null;
      actionRetryAfterSec = null;
    }
    _lastActionRetry = retry;
    notifyListeners();
  }

  void clearActionError() {
    actionError = null;
    actionErrorCode = null;
    actionRequestId = null;
    actionRetryAfterSec = null;
    actionContext = null;
    _lastActionRetry = null;
    notifyListeners();
  }

  bool get canRetryLastAction => _lastActionRetry != null;

  Future<bool> retryLastAction() async {
    final retry = _lastActionRetry;
    if (retry == null || retryingLastAction) return false;
    retryingLastAction = true;
    notifyListeners();
    try {
      final ok = await retry();
      if (ok) {
        clearActionError();
      }
      return ok;
    } finally {
      retryingLastAction = false;
      notifyListeners();
    }
  }

  /// WS state
  bool aiThinking = false; // AI is currently generating a response
  bool wsReconnecting = false; // WS reconnect in progress
  StreamSubscription<WsRoomEvent>? _wsSub;

  /// Online user IDs received from WS presence events
  List<String> onlineUserIds = [];

  String? get myUserId => ProjectService.currentUserId;

  bool _isLatestRoomToken(int token) => !_disposed && _roomLoadToken == token;

  bool _isActiveRoomLoad(int token, String roomId) {
    return !_disposed && _roomLoadToken == token && currentRoom?.id == roomId;
  }

  Future<void> openRoom(Room room) async {
    debugPrint('$_tag openRoom: ${room.id} ("${room.name}")');
    final loadToken = ++_roomLoadToken;
    // Close previous WS subscription
    final previousRoomId = currentRoom?.id;
    await _wsSub?.cancel();
    if (!_isLatestRoomToken(loadToken)) return;
    if (previousRoomId != null) _svc.unsubscribeFromRoom(previousRoomId);
    _wsSub = null;
    aiThinking = false;
    wsReconnecting = false;
    onlineUserIds = [];
    currentRoom = room;
    messages = [];
    artifacts = [];
    memoryItems = [];
    missions = [];
    decisions = [];
    tasks = [];
    shareHistory = [];
    slackIntegration = null;
    notionIntegration = null;
    executionPulse = null;
    decisionPack = null;
    decisionPackAggregate = null;
    decisionPackReadiness = null;
    feedbackDigest = null;
    lastDecisionPackShare = null;
    sendingMessage = false;
    sendError = null;
    messagesError = null;
    loadingMessages = true;
    loadingIntegrations = false;
    loadingShareHistory = false;
    loadingExecutionPulse = false;
    notifyListeners();

    try {
      final result = await _svc.getMessages(room.id);
      final primaryResults = await Future.wait([
        _svc.listDecisions(room.id),
        _svc.listTasks(room.id),
      ]);
      if (!_isActiveRoomLoad(loadToken, room.id)) return;

      currentRoom = result.room;
      messages = result.messages;
      decisions = primaryResults[0] as List<WorkspaceDecision>;
      tasks = primaryResults[1] as List<WorkspaceTask>;
      debugPrint(
        '$_tag openRoom: loaded primary data '
        '(${messages.length} messages, ${decisions.length} decisions, ${tasks.length} tasks)',
      );
    } catch (e) {
      debugPrint('$_tag openRoom: error loading messages — $e');
      messagesError = _errorMessage(e);
    } finally {
      if (_isActiveRoomLoad(loadToken, room.id)) {
        loadingMessages = false;
        notifyListeners();
      }
    }

    if (!_isActiveRoomLoad(loadToken, room.id)) return;
    // Subscribe to WS
    final stream = _svc.subscribeToRoom(room.id);
    _wsSub = stream.listen((event) {
      if (_isActiveRoomLoad(loadToken, room.id)) _onWsEvent(event);
    }, onError: (Object error) {
      if (!_isActiveRoomLoad(loadToken, room.id)) return;
      messagesError = _errorMessage(error);
      notifyListeners();
    });

    unawaited(_loadRoomSecondaryContext(room.id, loadToken));
  }

  Future<void> _loadRoomSecondaryContext(String roomId, int loadToken) async {
    if (!_isActiveRoomLoad(loadToken, roomId)) return;

    loadingIntegrations = true;
    loadingShareHistory = true;
    loadingExecutionPulse = true;
    notifyListeners();

    try {
      final secondaryResults = await Future.wait([
        _svc.listArtifacts(roomId),
        _svc.listMemory(roomId),
        _svc.listMissions(roomId),
      ]);
      if (_isActiveRoomLoad(loadToken, roomId)) {
        artifacts = secondaryResults[0] as List<RoomArtifact>;
        memoryItems = secondaryResults[1] as List<RoomMemory>;
        missions = secondaryResults[2] as List<RoomMission>;
      }

      try {
        final pulse = await _svc.getExecutionPulse(roomId);
        if (_isActiveRoomLoad(loadToken, roomId)) {
          executionPulse = pulse;
        }
      } catch (_) {
        if (_isActiveRoomLoad(loadToken, roomId)) {
          executionPulse = null;
        }
      }

      try {
        final integrationResults = await Future.wait([
          _svc.getSlackIntegrationStatus(roomId),
          _svc.getNotionIntegrationStatus(roomId),
          _svc.listShareHistory(roomId, limit: 12),
        ]);
        if (_isActiveRoomLoad(loadToken, roomId)) {
          slackIntegration = integrationResults[0] as RoomIntegrationStatus;
          notionIntegration = integrationResults[1] as RoomIntegrationStatus;
          shareHistory = integrationResults[2] as List<RoomShareHistoryItem>;
        }
      } catch (_) {
        if (_isActiveRoomLoad(loadToken, roomId)) {
          slackIntegration = null;
          notionIntegration = null;
          shareHistory = [];
        }
      }
    } finally {
      if (_isActiveRoomLoad(loadToken, roomId)) {
        loadingIntegrations = false;
        loadingShareHistory = false;
        loadingExecutionPulse = false;
        notifyListeners();
      }
    }
  }

  Future<void> _resyncAfterReconnect() async {
    final room = currentRoom;
    if (room == null) return;
    final token = _roomLoadToken;
    try {
      final result = await _svc.getMessages(room.id);
      final taskList = await _svc.listTasks(room.id);
      final decisionList = await _svc.listDecisions(room.id);
      if (!_isActiveRoomLoad(token, room.id)) return;
      messages = {for (final message in [...messages, ...result.messages]) message.id: message}.values.toList()
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      tasks = taskList;
      decisions = decisionList;
      notifyListeners();
    } catch (error) {
      if (!_isActiveRoomLoad(token, room.id)) return;
      messagesError = _errorMessage(error);
      notifyListeners();
    }
  }

  void _onWsEvent(WsRoomEvent event) {
    if (event.raw['type'] == 'task_updated' && event.raw['task'] is Map) {
      final task = WorkspaceTask.fromJson(
          Map<String, dynamic>.from(event.raw['task'] as Map));
      final index = tasks.indexWhere((item) => item.id == task.id);
      if (index < 0) {
        tasks.add(task);
      } else {
        tasks[index] = task;
      }
      notifyListeners();
      return;
    }
    switch (event.type) {
      case WsRoomEventType.joined:
        if (wsReconnecting) unawaited(_resyncAfterReconnect());
        wsReconnecting = false;
        aiThinking = false;
        notifyListeners();

      case WsRoomEventType.message:
        final msg = event.message;
        if (msg == null) return;

        // Remove streaming placeholder if this final message carries a tempId
        final tempId = event.raw['message']?['tempId']?.toString();
        if (tempId != null) {
          messages.removeWhere((m) => m.id == tempId);
        }

        // Messages from other participants and AI: add or update in-place.
        final idx = messages.indexWhere((m) => m.id == msg.id);
        if (idx >= 0) {
          messages[idx] = msg;
        } else {
          messages.add(msg);
        }
        if (msg.isAI) aiThinking = false;
        notifyListeners();

      case WsRoomEventType.typing:
        // AI starts typing — show indicator
        if (event.userId == 'ai') {
          aiThinking = true;
          notifyListeners();
        }

      case WsRoomEventType.messageChunk:
        // Streaming partial AI response — accumulate into a placeholder bubble
        final tempId = event.tempId;
        final delta = event.delta; // cumulative content so far
        if (tempId == null || delta == null) return;
        final idx = messages.indexWhere((m) => m.id == tempId);
        if (idx >= 0) {
          // Update existing placeholder in-place with more content
          final existing = messages[idx];
          messages[idx] = RoomMessage(
            id: existing.id,
            roomId: existing.roomId,
            senderId: existing.senderId,
            senderName: existing.senderName,
            isAI: true,
            content: delta,
            type: 'ai',
            documentTitle: null,
            challenges: const [],
            data: const {},
            createdAt: existing.createdAt,
          );
        } else {
          // First chunk — create a streaming placeholder
          messages.add(RoomMessage(
            id: tempId,
            roomId: currentRoom?.id ?? '',
            senderId: 'ai',
            senderName: 'IA',
            isAI: true,
            content: delta,
            type: 'ai',
            documentTitle: null,
            challenges: const [],
            data: const {},
            createdAt: DateTime.now(),
          ));
        }
        aiThinking = false; // replace spinner with live text
        notifyListeners();

      case WsRoomEventType.challenge:
        final challenge = event.challenge;
        final msgId = event.messageId;
        if (challenge == null || msgId == null) return;
        final idx = messages.indexWhere((m) => m.id == msgId);
        if (idx >= 0) {
          messages[idx] = messages[idx].withChallenge(challenge);
          notifyListeners();
        }

      case WsRoomEventType.artifactCreated:
        final artifact = event.artifact;
        if (artifact == null) return;
        final idx = artifacts.indexWhere((a) => a.id == artifact.id);
        if (idx >= 0) {
          artifacts[idx] = artifact;
        } else {
          artifacts.insert(0, artifact);
        }
        notifyListeners();

      case WsRoomEventType.artifactVersionCreated:
        final artifactId = event.artifactId;
        final version = event.version;
        if (artifactId == null || version == null) return;
        final idx = artifacts.indexWhere((a) => a.id == artifactId);
        if (idx >= 0) {
          final current = artifacts[idx];
          artifacts[idx] = RoomArtifact(
            id: current.id,
            roomId: current.roomId,
            title: current.title,
            kind: current.kind,
            status: current.status,
            currentVersionId: version.id,
            currentVersion: version,
            updatedAt: DateTime.now(),
          );
          notifyListeners();
        }

      case WsRoomEventType.missionStatus:
        final mission = event.mission;
        if (mission == null) return;
        final idx = missions.indexWhere((m) => m.id == mission.id);
        if (idx >= 0) {
          missions[idx] = mission;
        } else {
          missions.insert(0, mission);
        }
        notifyListeners();

      case WsRoomEventType.decisionCreated:
      case WsRoomEventType.researchAttached:
      case WsRoomEventType.synthesisSuggested:
      case WsRoomEventType.briefSuggested:
        final msg = event.message;
        if (msg == null) return;
        final idx = messages.indexWhere((m) => m.id == msg.id);
        if (idx >= 0) {
          messages[idx] = msg;
        } else {
          messages.add(msg);
        }
        notifyListeners();

      case WsRoomEventType.presence:
        onlineUserIds = event.userIds;
        notifyListeners();

      case WsRoomEventType.reconnecting:
        wsReconnecting = true;
        notifyListeners();

      default:
        break;
    }
  }

  // ── Sending a message ─────────────────────────────────────────────────────────

  bool sendingMessage = false;
  String? sendError;

  Future<bool> sendMessage(String content, {String? displayName}) async {
    final room = currentRoom;
    if (room == null || sendingMessage || content.trim().isEmpty) return false;
    final token = _roomLoadToken;
    sendingMessage = true;
    sendError = null;
    final command = RegExp(
            r'(@ia\b|^/(doc|mission|search|decide|brief|share)\b)',
            caseSensitive: false)
        .hasMatch(content);
    if (command) aiThinking = true;
    notifyListeners();
    try {
      final saved =
          await _svc.sendMessage(room.id, content, displayName: displayName);
      if (!_isActiveRoomLoad(token, room.id)) return true;
      final index = messages.indexWhere((message) => message.id == saved.id);
      if (index < 0) {
        messages.add(saved);
      } else {
        messages[index] = saved;
      }
      return true;
    } catch (e) {
      if (_isActiveRoomLoad(token, room.id)) {
        sendError = _errorMessage(e);
        if (command) aiThinking = false;
      }
      return false;
    } finally {
      if (_isActiveRoomLoad(token, room.id)) {
        sendingMessage = false;
        notifyListeners();
      }
    }
  }

  // ── AI Directives ─────────────────────────────────────────────────────────────

  Future<bool> updateDirectives(String directives) async {
    final room = currentRoom;
    if (room == null) return false;
    clearActionError();
    try {
      await _svc.updateDirectives(room.id, directives);
      currentRoom = Room(
        id: room.id,
        name: room.name,
        type: room.type,
        purpose: room.purpose,
        templateId: room.templateId,
        templateVersion: room.templateVersion,
        visibility: room.visibility,
        ownerId: room.ownerId,
        members: room.members,
        aiDirectives: directives,
        pinnedArtifactId: room.pinnedArtifactId,
        lastActivityAt: room.lastActivityAt,
        updatedAt: DateTime.now(),
      );
      notifyListeners();
      return true;
    } catch (e) {
      _setActionError(
        e,
        context: 'directives',
        retry: () => updateDirectives(directives),
      );
      return false;
    }
  }

  // ── Challenges ────────────────────────────────────────────────────────────────

  Future<bool> addChallenge(
    String messageId,
    String content, {
    String? displayName,
  }) async {
    final room = currentRoom;
    if (room == null) return false;
    clearActionError();
    try {
      final challenge = await _svc.addChallenge(
        room.id,
        messageId,
        content,
        displayName: displayName,
      );
      final idx = messages.indexWhere((m) => m.id == messageId);
      if (idx >= 0) {
        messages[idx] = messages[idx].withChallenge(challenge);
        notifyListeners();
      }
      return true;
    } catch (e) {
      _setActionError(
        e,
        context: 'challenge',
        retry: () => addChallenge(messageId, content, displayName: displayName),
      );
      return false;
    }
  }

  // ── Document upload ────────────────────────────────────────────────────────────

  Future<bool> uploadDocument(
    String content, {
    String? title,
    String? displayName,
  }) async {
    final room = currentRoom;
    if (room == null) return false;
    clearActionError();
    try {
      final msg = await _svc.uploadDocument(
        room.id,
        content,
        title: title,
        displayName: displayName,
      );
      // WS will broadcast it; only add if WS is slow / not connected
      final idx = messages.indexWhere((m) => m.id == msg.id);
      if (idx < 0) {
        messages.add(msg);
        notifyListeners();
      }
      return true;
    } catch (e) {
      _setActionError(
        e,
        context: 'upload_document',
        retry: () =>
            uploadDocument(content, title: title, displayName: displayName),
      );
      return false;
    }
  }

  Future<bool> createArtifact(
    String title,
    String content, {
    String kind = 'canvas',
  }) async {
    final room = currentRoom;
    if (room == null) return false;
    clearActionError();
    try {
      final artifact = await _svc.createArtifact(
        room.id,
        title: title,
        content: content,
        kind: kind,
      );
      final idx = artifacts.indexWhere((a) => a.id == artifact.id);
      if (idx >= 0) {
        artifacts[idx] = artifact;
      } else {
        artifacts.insert(0, artifact);
      }
      notifyListeners();
      return true;
    } catch (e) {
      _setActionError(
        e,
        context: 'create_artifact',
        retry: () => createArtifact(title, content, kind: kind),
      );
      return false;
    }
  }

  Future<bool> reviseArtifact(
    String artifactId,
    String instructions,
  ) async {
    final room = currentRoom;
    if (room == null) return false;
    actionError = null;
    try {
      final artifact = await _svc.reviseArtifact(
        room.id,
        artifactId,
        instructions: instructions,
      );
      final idx = artifacts.indexWhere((a) => a.id == artifact.id);
      if (idx >= 0) {
        artifacts[idx] = artifact;
      } else {
        artifacts.insert(0, artifact);
      }
      notifyListeners();
      return true;
    } catch (e) {
      actionError = _errorMessage(e);
      return false;
    }
  }

  Future<List<ArtifactVersion>> fetchVersions(String artifactId) async {
    final room = currentRoom;
    if (room == null) return [];
    actionError = null;
    try {
      return await _svc.fetchArtifactVersions(room.id, artifactId);
    } catch (e) {
      actionError = _errorMessage(e);
      return [];
    }
  }

  Future<bool> approveVersion(String artifactId, String versionId) async {
    final room = currentRoom;
    if (room == null) return false;
    actionError = null;
    try {
      await _svc.approveArtifactVersion(room.id, artifactId, versionId);
      await _refreshArtifact(room.id, artifactId);
      return true;
    } catch (e) {
      actionError = _errorMessage(e);
      return false;
    }
  }

  Future<bool> rejectVersion(
    String artifactId,
    String versionId, {
    String reason = '',
  }) async {
    final room = currentRoom;
    if (room == null) return false;
    actionError = null;
    try {
      await _svc.rejectArtifactVersion(room.id, artifactId, versionId,
          reason: reason);
      await _refreshArtifact(room.id, artifactId);
      return true;
    } catch (e) {
      actionError = _errorMessage(e);
      return false;
    }
  }

  Future<bool> updateArtifactStatus(String artifactId, String status) async {
    final room = currentRoom;
    if (room == null) return false;
    actionError = null;
    try {
      final updated =
          await _svc.updateArtifactStatus(room.id, artifactId, status);
      final idx = artifacts.indexWhere((a) => a.id == artifactId);
      if (idx >= 0) artifacts[idx] = updated;
      notifyListeners();
      return true;
    } catch (e) {
      actionError = _errorMessage(e);
      return false;
    }
  }

  Future<ArtifactVersion?> addComment(
    String artifactId,
    String versionId,
    String content, {
    String? displayName,
  }) async {
    final room = currentRoom;
    if (room == null) return null;
    actionError = null;
    try {
      final version = await _svc.commentArtifactVersion(
        room.id,
        artifactId,
        versionId,
        content: content,
        displayName: displayName,
      );
      return version;
    } catch (e) {
      actionError = _errorMessage(e);
      return null;
    }
  }

  Future<ArtifactVersion?> resolveComment(
    String artifactId,
    String versionId,
    String commentId, {
    bool resolved = true,
  }) async {
    final room = currentRoom;
    if (room == null) return null;
    actionError = null;
    try {
      return await _svc.resolveArtifactComment(
        room.id,
        artifactId,
        versionId,
        commentId,
        resolved: resolved,
      );
    } catch (e) {
      actionError = _errorMessage(e);
      return null;
    }
  }

  Future<void> _refreshArtifact(String roomId, String artifactId) async {
    final list = await _svc.listArtifacts(roomId);
    final updated = list.firstWhere(
      (a) => a.id == artifactId,
      orElse: () => artifacts.firstWhere(
        (a) => a.id == artifactId,
        orElse: () => artifacts.first,
      ),
    );
    final idx = artifacts.indexWhere((a) => a.id == artifactId);
    if (idx >= 0) artifacts[idx] = updated;
    notifyListeners();
  }

  Future<bool> addMemory(String content, {String type = 'fact'}) async {
    final room = currentRoom;
    if (room == null) return false;
    clearActionError();
    try {
      await _svc.addMemory(room.id, content: content, type: type);
      memoryItems = await _svc.listMemory(room.id);
      notifyListeners();
      return true;
    } catch (e) {
      _setActionError(
        e,
        context: 'add_memory',
        retry: () => addMemory(content, type: type),
      );
      return false;
    }
  }

  Future<bool> createMission(String prompt, {String agentType = 'auto'}) async {
    final room = currentRoom;
    if (room == null) return false;
    clearActionError();
    try {
      await _svc.postMission(room.id, prompt, agentType: agentType);
      aiThinking = true;
      unawaited(AnalyticsManager().logFeatureUsed(
        feature: 'mission_created',
        parameters: {'agentType': agentType},
      ));
      notifyListeners();
      return true;
    } catch (e) {
      _setActionError(
        e,
        context: 'create_mission',
        retry: () => createMission(prompt, agentType: agentType),
      );
      return false;
    }
  }

  Future<DecisionExtractionResult?> previewMissionExtraction(
    String missionId,
  ) async {
    final room = currentRoom;
    if (room == null) return null;
    actionError = null;
    try {
      return await _svc.extractMissionDecisions(
        room.id,
        missionId,
        persist: false,
      );
    } catch (e) {
      actionError = _errorMessage(e);
      notifyListeners();
      return null;
    }
  }

  Future<DecisionExtractionResult?> persistMissionExtraction(
    String missionId,
  ) async {
    final room = currentRoom;
    if (room == null) return null;
    actionError = null;
    try {
      final result = await _svc.extractMissionDecisions(
        room.id,
        missionId,
        persist: true,
      );
      decisions = await _svc.listDecisions(room.id);
      tasks = await _svc.listTasks(room.id);
      notifyListeners();
      return result;
    } catch (e) {
      actionError = _errorMessage(e);
      notifyListeners();
      return null;
    }
  }

  Future<WorkspaceDecision?> createDecision({
    required String title,
    String summary = '',
    String sourceType = 'manual',
  }) async {
    final room = currentRoom;
    if (room == null) return null;
    actionError = null;
    try {
      final created = await _svc.createDecision(
        room.id,
        title: title,
        summary: summary,
        sourceType: sourceType,
      );
      decisions.insert(0, created);
      await refreshExecutionPulse(silent: true);
      notifyListeners();
      return created;
    } catch (e) {
      actionError = _errorMessage(e);
      notifyListeners();
      return null;
    }
  }

  Future<WorkspaceDecision?> updateDecision(
    WorkspaceDecision decision, {
    String? title,
    String? summary,
    String? status,
    String? ownerId,
    String? ownerName,
    DateTime? dueDate,
    bool clearDueDate = false,
  }) async {
    final room = currentRoom;
    if (room == null) return null;
    actionError = null;
    try {
      final updated = await _svc.updateDecision(
        room.id,
        decision.id,
        title: title,
        summary: summary,
        status: status,
        ownerId: ownerId,
        ownerName: ownerName,
        dueDate: dueDate,
        clearDueDate: clearDueDate,
      );
      final idx = decisions.indexWhere((item) => item.id == updated.id);
      if (idx >= 0) {
        decisions[idx] = updated;
      } else {
        decisions.insert(0, updated);
      }
      await refreshExecutionPulse(silent: true);
      notifyListeners();
      return updated;
    } catch (e) {
      actionError = _errorMessage(e);
      notifyListeners();
      return null;
    }
  }

  /// Convert a decision into tasks (calls POST /:id/decisions/:decisionId/convert).
  /// Returns the created tasks, appended to [tasks]. Returns null on error.
  Future<List<WorkspaceTask>?> convertDecisionToTasks(
    WorkspaceDecision decision, {
    required List<Map<String, dynamic>> taskDrafts,
  }) async {
    final room = currentRoom;
    if (room == null) return null;
    actionError = null;
    try {
      final created = await _svc.convertDecisionToTasks(
        room.id,
        decision.id,
        tasks: taskDrafts,
      );
      tasks = [...tasks, ...created];
      await refreshExecutionPulse(silent: true);
      notifyListeners();
      return created;
    } catch (e) {
      actionError = _errorMessage(e);
      notifyListeners();
      return null;
    }
  }

  /// AI-extract decisions + tasks from recent chat history, optionally persisting them.
  Future<DecisionExtractionResult?> extractDecisionsFromChat({
    bool persist = false,
    int recentLimit = 30,
  }) async {
    final room = currentRoom;
    if (room == null) return null;
    actionError = null;
    try {
      final result = await _svc.extractDecisionsFromChat(
        room.id,
        persist: persist,
        recentLimit: recentLimit,
      );
      if (persist) {
        decisions = await _svc.listDecisions(room.id);
        tasks = await _svc.listTasks(room.id);
        await refreshExecutionPulse(silent: true);
        notifyListeners();
      }
      return result;
    } catch (e) {
      actionError = _errorMessage(e);
      notifyListeners();
      return null;
    }
  }

  void applyTaskUpdate(String roomId, WorkspaceTask updated) {
    if (currentRoom?.id != roomId) return;
    final index = tasks.indexWhere((task) => task.id == updated.id);
    if (index < 0) { tasks.add(updated); } else { tasks[index] = updated; }
    notifyListeners();
  }

  Future<WorkspaceTask?> updateTask(
    WorkspaceTask task, {
    String? title,
    String? description,
    String? status,
    String? ownerId,
    String? ownerName,
    DateTime? dueDate,
    bool clearDueDate = false,
  }) async {
    final room = currentRoom;
    if (room == null) return null;
    final loadToken = _roomLoadToken;
    actionError = null;
    try {
      final updated = await _svc.updateTask(
        room.id,
        task.id,
        title: title,
        description: description,
        status: status,
        ownerId: ownerId,
        ownerName: ownerName,
        dueDate: dueDate,
        clearDueDate: clearDueDate,
      );
      if (!_isActiveRoomLoad(loadToken, room.id)) return updated;
      final idx = tasks.indexWhere((item) => item.id == updated.id);
      if (idx >= 0) {
        tasks[idx] = updated;
      } else {
        tasks.insert(0, updated);
      }
      await refreshExecutionPulse(silent: true);
      notifyListeners();
      return updated;
    } catch (e) {
      actionError = _errorMessage(e);
      notifyListeners();
      return null;
    }
  }

  Future<WorkspaceTask?> createTask({
    required String title,
    String description = '',
    String ownerId = '',
    String ownerName = '',
    DateTime? dueDate,
  }) async {
    final room = currentRoom;
    if (room == null) return null;
    actionError = null;
    try {
      final created = await _svc.createTask(
        room.id,
        title: title,
        description: description,
        ownerId: ownerId,
        ownerName: ownerName,
        dueDate: dueDate,
      );
      tasks.insert(0, created);
      await refreshExecutionPulse(silent: true);
      notifyListeners();
      return created;
    } catch (e) {
      actionError = _errorMessage(e);
      notifyListeners();
      return null;
    }
  }

  Future<void> refreshIntegrationStatus() async {
    final room = currentRoom;
    if (room == null) return;
    loadingIntegrations = true;
    notifyListeners();
    try {
      final results = await Future.wait<RoomIntegrationStatus>([
        _svc.getSlackIntegrationStatus(room.id),
        _svc.getNotionIntegrationStatus(room.id),
      ]);
      slackIntegration = results[0];
      notionIntegration = results[1];
    } catch (e) {
      actionError = _errorMessage(e);
    } finally {
      loadingIntegrations = false;
      notifyListeners();
    }
  }

  Future<bool> connectSlackIntegration({
    required String botToken,
    required String channelId,
  }) async {
    final room = currentRoom;
    if (room == null) return false;
    actionError = null;
    notifyListeners();
    try {
      await _svc.connectSlackIntegration(
        room.id,
        botToken: botToken,
        channelId: channelId,
      );
      unawaited(AnalyticsManager().logFeatureUsed(
        feature: 'integration_connected',
        parameters: {'provider': 'slack'},
      ));
      await refreshIntegrationStatus();
      return true;
    } catch (e) {
      actionError = _errorMessage(e);
      notifyListeners();
      return false;
    }
  }

  Future<bool> disconnectSlackIntegration() async {
    final room = currentRoom;
    if (room == null) return false;
    actionError = null;
    notifyListeners();
    try {
      await _svc.disconnectSlackIntegration(room.id);
      await refreshIntegrationStatus();
      return true;
    } catch (e) {
      actionError = _errorMessage(e);
      notifyListeners();
      return false;
    }
  }

  Future<bool> connectNotionIntegration({
    required String apiToken,
    required String parentPageId,
  }) async {
    final room = currentRoom;
    if (room == null) return false;
    actionError = null;
    notifyListeners();
    try {
      await _svc.connectNotionIntegration(
        room.id,
        apiToken: apiToken,
        parentPageId: parentPageId,
      );
      unawaited(AnalyticsManager().logFeatureUsed(
        feature: 'integration_connected',
        parameters: {'provider': 'notion'},
      ));
      await refreshIntegrationStatus();
      return true;
    } catch (e) {
      actionError = _errorMessage(e);
      notifyListeners();
      return false;
    }
  }

  Future<List<NotionPageOption>> discoverNotionPages({
    required String apiToken,
    String query = '',
    int limit = 20,
  }) async {
    final room = currentRoom;
    if (room == null) return const [];
    actionError = null;
    loadingNotionPages = true;
    notifyListeners();
    try {
      return await _svc.discoverNotionPages(
        room.id,
        apiToken: apiToken,
        query: query,
        limit: limit,
      );
    } catch (e) {
      actionError = _errorMessage(e);
      return const [];
    } finally {
      loadingNotionPages = false;
      notifyListeners();
    }
  }

  Future<bool> disconnectNotionIntegration() async {
    final room = currentRoom;
    if (room == null) return false;
    actionError = null;
    notifyListeners();
    try {
      await _svc.disconnectNotionIntegration(room.id);
      await refreshIntegrationStatus();
      return true;
    } catch (e) {
      actionError = _errorMessage(e);
      notifyListeners();
      return false;
    }
  }

  Future<void> refreshShareHistory({
    String? target,
    String? status,
    int limit = 12,
  }) async {
    final room = currentRoom;
    if (room == null) return;
    loadingShareHistory = true;
    notifyListeners();
    try {
      shareHistory = await _svc.listShareHistory(
        room.id,
        target: target,
        status: status,
        limit: limit,
      );
    } catch (e) {
      actionError = _errorMessage(e);
    } finally {
      loadingShareHistory = false;
      notifyListeners();
    }
  }

  Future<bool> shareToIntegration({
    required String target,
    String note = '',
  }) async {
    final room = currentRoom;
    if (room == null) return false;
    actionError = null;
    notifyListeners();
    try {
      await _svc.shareToIntegration(
        room.id,
        target: target,
        note: note,
      );
      unawaited(AnalyticsManager().logFeatureUsed(
        feature: 'integration_shared',
        parameters: {'target': target},
      ));
      await refreshShareHistory(limit: 12);
      return true;
    } catch (e) {
      actionError = _errorMessage(e);
      notifyListeners();
      return false;
    }
  }

  Future<bool> loadDecisionPack({
    String mode = 'checklist',
    bool includeOpenTasks = true,
    int limit = 10,
  }) async {
    final room = currentRoom;
    if (room == null) return false;
    actionError = null;
    loadingDecisionPack = true;
    notifyListeners();
    try {
      decisionPack = await _svc.getDecisionPack(
        room.id,
        mode: mode,
        includeOpenTasks: includeOpenTasks,
        limit: limit,
      );
      await _svc.trackDecisionPackEvent(
        room.id,
        eventType: 'viewed',
        mode: mode,
      );
      return true;
    } catch (e) {
      actionError = _errorMessage(e);
      return false;
    } finally {
      loadingDecisionPack = false;
      notifyListeners();
    }
  }

  Future<bool> setDecisionPackMode(String mode) async {
    assert(mode == 'checklist' || mode == 'executive');
    decisionPackMode = mode;
    notifyListeners();
    if (currentRoom != null) {
      return loadDecisionPack(mode: mode);
    }
    return true;
  }

  Future<bool> shareDecisionPack({
    required String target,
    String mode = 'executive',
    String note = '',
  }) async {
    final room = currentRoom;
    if (room == null) return false;
    actionError = null;
    lastDecisionPackShare = null;
    notifyListeners();
    try {
      lastDecisionPackShare = await _svc.shareDecisionPack(
        room.id,
        target: target,
        mode: mode,
        note: note,
      );
      await _svc.trackDecisionPackEvent(
        room.id,
        eventType: 'shared',
        mode: mode,
        target: target,
      );
      unawaited(AnalyticsManager().logFeatureUsed(
        feature: 'decision_pack_shared',
        parameters: {'target': target, 'mode': mode},
      ));
      await refreshShareHistory(limit: 12);
      return true;
    } catch (e) {
      unawaited(_svc.trackDecisionPackEvent(
        room.id,
        eventType: 'share_failed',
        mode: mode,
        target: target,
      ));
      actionError = _errorMessage(e);
      notifyListeners();
      return false;
    }
  }

  Future<bool> refreshDecisionPackReadiness() async {
    final room = currentRoom;
    if (room == null) return false;
    loadingDecisionPackReadiness = true;
    actionError = null;
    notifyListeners();
    try {
      decisionPackReadiness = await _svc.getDecisionPackReadiness(room.id);
      return true;
    } catch (e) {
      actionError = _errorMessage(e);
      return false;
    } finally {
      loadingDecisionPackReadiness = false;
      notifyListeners();
    }
  }

  Future<bool> refreshExecutionPulse({bool silent = false}) async {
    final room = currentRoom;
    if (room == null) return false;
    if (!silent) {
      loadingExecutionPulse = true;
      notifyListeners();
    }
    try {
      executionPulse = await _svc.getExecutionPulse(room.id);
      return true;
    } catch (e) {
      actionError = _errorMessage(e);
      return false;
    } finally {
      loadingExecutionPulse = false;
      if (!silent) {
        notifyListeners();
      }
    }
  }

  Future<bool> loadFeedbackDigest({bool silent = false}) async {
    final room = currentRoom;
    if (room == null) return false;
    if (!silent) {
      loadingFeedbackDigest = true;
      notifyListeners();
    }
    try {
      feedbackDigest = await _svc.getFeedbackDigest(room.id);
      return true;
    } catch (e) {
      actionError = _errorMessage(e);
      return false;
    } finally {
      loadingFeedbackDigest = false;
      if (!silent) {
        notifyListeners();
      }
    }
  }

  Future<bool> refreshDecisionPackAggregate({int sinceDays = 7}) async {
    final room = currentRoom;
    if (room == null) return false;
    loadingDecisionPackAggregate = true;
    notifyListeners();
    try {
      decisionPackAggregate = await _svc.getDecisionPackAggregate(
        room.id,
        sinceDays: sinceDays,
      );
      return true;
    } catch (e) {
      actionError = _errorMessage(e);
      return false;
    } finally {
      loadingDecisionPackAggregate = false;
      notifyListeners();
    }
  }

  // ── Invite link ────────────────────────────────────────────────────────────────

  Future<String?> getInviteLink() async {
    final room = currentRoom;
    if (room == null) return null;
    actionError = null;
    try {
      return await _svc.getInviteLink(room.id);
    } catch (e) {
      actionError = _errorMessage(e);
      return null;
    }
  }

  // ── Cleanup ───────────────────────────────────────────────────────────────────

  Future<void> closeRoom() async {
    await _wsSub?.cancel();
    _wsSub = null;
    if (currentRoom != null) {
      _svc.unsubscribeFromRoom(currentRoom!.id);
    }
    currentRoom = null;
    messages = [];
    artifacts = [];
    memoryItems = [];
    missions = [];
    decisions = [];
    tasks = [];
    shareHistory = [];
    decisionPack = null;
    decisionPackMode = 'checklist';
    decisionPackAggregate = null;
    decisionPackReadiness = null;
    executionPulse = null;
    feedbackDigest = null;
    lastDecisionPackShare = null;
    slackIntegration = null;
    notionIntegration = null;
    loadingNotionPages = false;
    loadingShareHistory = false;
    loadingDecisionPack = false;
    loadingDecisionPackAggregate = false;
    loadingExecutionPulse = false;
    loadingFeedbackDigest = false;
    loadingIntegrations = false;
    aiThinking = false;
    wsReconnecting = false;
    onlineUserIds = [];
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _roomLoadToken++;
    if (currentRoom != null) _svc.unsubscribeFromRoom(currentRoom!.id);
    _wsSub?.cancel();
    super.dispose();
  }

  /// Submit v1 relevance feedback on an AI message.
  /// Optimistically updates the message in the local list.
  Future<void> submitMessageFeedback({
    required String messageId,
    required int rating,
    String? reason,
    Map<String, dynamic>? metadata,
  }) async {
    final room = currentRoom;
    if (room == null) return;
    final ratingLabel =
        rating == 1 ? 'pertinent' : (rating == 0 ? 'moyen' : 'hors_sujet');
    final hasReason = (reason ?? '').trim().isNotEmpty;
    final isRetry = _feedbackFailedMessageIds.contains(messageId);

    // Optimistic update
    final idx = messages.indexWhere((m) => m.id == messageId);
    if (idx >= 0) {
      final msg = messages[idx];
      final prevRating = msg.userRating;
      final newThumbsUp =
          msg.thumbsUp + (rating == 1 ? 1 : 0) - (prevRating == 1 ? 1 : 0);
      final newThumbsDown =
          msg.thumbsDown + (rating == -1 ? 1 : 0) - (prevRating == -1 ? 1 : 0);
      messages[idx] = msg.withFeedback(
        thumbsUp: newThumbsUp.clamp(0, 99999),
        thumbsDown: newThumbsDown.clamp(0, 99999),
        userRating: rating,
        userRatingLabel:
            rating == 1 ? 'pertinent' : (rating == 0 ? 'moyen' : 'hors_sujet'),
      );
      notifyListeners();
    }

    try {
      final result = await _svc.submitMessageFeedback(
        roomId: room.id,
        messageId: messageId,
        rating: rating,
        reason: reason,
        metadata: metadata,
      );

      if (isRetry) {
        unawaited(_logFeedbackSignal(
          outcome: 'retried',
          ratingLabel: ratingLabel,
          hasReason: hasReason,
          surface: 'salon',
        ));
      }
      _feedbackFailedMessageIds.remove(messageId);
      unawaited(_logFeedbackSignal(
        outcome: 'submitted',
        ratingLabel: result['userRatingLabel']?.toString() ?? ratingLabel,
        hasReason: (result['userReason']?.toString() ?? '').trim().isNotEmpty ||
            hasReason,
        surface: 'salon',
      ));

      // Reconcile with server truth
      if (idx >= 0) {
        messages[idx] = messages[idx].withFeedback(
          thumbsUp:
              (result['thumbsUp'] as num?)?.toInt() ?? messages[idx].thumbsUp,
          thumbsDown: (result['thumbsDown'] as num?)?.toInt() ??
              messages[idx].thumbsDown,
          userRating: (result['userRating'] as num?)?.toInt() ?? rating,
          userRatingLabel: result['userRatingLabel']?.toString() ??
              messages[idx].userRatingLabel,
        );
        notifyListeners();
      }
    } catch (e) {
      _feedbackFailedMessageIds.add(messageId);
      unawaited(_logFeedbackSignal(
        outcome: 'failed',
        ratingLabel: ratingLabel,
        hasReason: hasReason,
        surface: 'salon',
      ));
      // Revert optimistic on failure
      if (idx >= 0) {
        final msg = messages[idx];
        messages[idx] = msg.withFeedback(
          thumbsUp: msg.thumbsUp,
          thumbsDown: msg.thumbsDown,
          userRating: 0,
          userRatingLabel: '',
        );
        notifyListeners();
      }
      actionError = _errorMessage(e);
      notifyListeners();
    }
  }
}
