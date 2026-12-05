import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:hackit_mvp_flutter/models/room.dart';
import 'package:hackit_mvp_flutter/providers/room_provider.dart';
import 'package:hackit_mvp_flutter/services/room_service.dart';

class DeferredService extends RoomService {
  final roomList = Completer<List<Room>>();
  final pendingMessages =
      <String, Completer<({List<RoomMessage> messages, Room room})>>{};
  final subscriptions = <String>[];
  final unsubscribed = <String>[];
  int listCalls = 0, createCalls = 0;
  @override
  Future<List<Room>> listRooms() {
    listCalls++;
    return roomList.future;
  }

  @override
  Future<({List<RoomMessage> messages, Room room})> getMessages(String id) =>
      (pendingMessages[id] ??= Completer()).future;
  @override
  Future<List<WorkspaceDecision>> listDecisions(String id) async => [];
  @override
  Future<List<WorkspaceTask>> listTasks(String id) async => [];
  @override
  Future<List<RoomArtifact>> listArtifacts(String id) async => [];
  @override
  Future<List<RoomMemory>> listMemory(String id) async => [];
  @override
  Future<List<RoomMission>> listMissions(String id) async => [];
  @override
  Stream<WsRoomEvent> subscribeToRoom(String id) {
    subscriptions.add(id);
    return const Stream.empty();
  }

  @override
  void unsubscribeFromRoom(String id) {
    unsubscribed.add(id);
  }

  @override
  Future<ExecutionPulse> getExecutionPulse(String id) async =>
      throw Exception('Unavailable');
  @override
  Future<Room> createRoom(
      {required String name,
      String type = 'group',
      List<Map<String, String>> members = const [],
      String? displayName,
      String? templateId,
      String? templateVersion,
      String? purpose}) async {
    createCalls++;
    throw Exception('Unexpected creation');
  }
}

void main() {
  test(
      'concurrent room loads await one request and failures never create an empty replacement',
      () async {
    final service = DeferredService();
    final provider = RoomProvider(service: service);
    final first = provider.loadRooms();
    final second = provider.loadRooms();
    final ensure = provider.ensureCurrentRoom(createIfMissing: true);
    expect(service.listCalls, 1);
    service.roomList.completeError(Exception('offline'));
    await Future.wait([first, second]);
    expect(await ensure, false);
    expect(service.createCalls, 0);
    expect(provider.roomsError, contains('offline'));
    provider.dispose();
  });
  test(
      'a late room response cannot reopen the previous socket or overwrite the active room',
      () async {
    final service = DeferredService();
    final provider = RoomProvider(service: service);
    final a = Room.fromJson({'_id': 'a', 'name': 'A'});
    final b = Room.fromJson({'_id': 'b', 'name': 'B'});
    final loadA = provider.openRoom(a);
    await Future<void>.delayed(Duration.zero);
    final loadB = provider.openRoom(b);
    await Future<void>.delayed(Duration.zero);
    service.pendingMessages['b']!.complete((messages: <RoomMessage>[], room: b));
    await loadB;
    service.pendingMessages['a']!.complete((messages: <RoomMessage>[], room: a));
    await loadA;
    expect(provider.currentRoom?.id, 'b');
    expect(service.subscriptions, ['b']);
    expect(service.unsubscribed, contains('a'));
    provider.dispose();
    await Future<void>.delayed(Duration.zero);
  });
}
