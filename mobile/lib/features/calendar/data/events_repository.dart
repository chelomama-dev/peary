import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_client.dart';
import '../../../core/config.dart';
import '../../../core/demo/demo_store.dart';
import 'event_dtos.dart';

/// A group's appointments (`/api/groups/{groupId}/events`).
abstract interface class EventsRepository {
  /// Every event that overlaps [from]..[to] (both included). Not paged.
  Future<List<EventItem>> listEvents(
    String groupId, {
    required String from,
    required String to,
  });

  Future<EventItem> getEvent(String groupId, String eventId);

  Future<EventItem> createEvent(String groupId, CreateEventRequest request);

  Future<EventItem> updateEvent(
    String groupId,
    String eventId,
    UpdateEventRequest request,
  );

  Future<void> deleteEvent(String groupId, String eventId);
}

class HttpEventsRepository implements EventsRepository {
  const HttpEventsRepository(this._client);

  final ApiClient _client;

  @override
  Future<List<EventItem>> listEvents(
    String groupId, {
    required String from,
    required String to,
  }) async {
    final json = await _client.getJson(
      '/api/groups/$groupId/events',
      queryParameters: {'from': from, 'to': to},
    );
    return EventsList.fromJson(json).items;
  }

  @override
  Future<EventItem> getEvent(String groupId, String eventId) async {
    final json = await _client.getJson('/api/groups/$groupId/events/$eventId');
    return EventItem.fromJson(json);
  }

  @override
  Future<EventItem> createEvent(
    String groupId,
    CreateEventRequest request,
  ) async {
    final json = await _client.postJson(
      '/api/groups/$groupId/events',
      data: request.toJson(),
    );
    return EventItem.fromJson(json);
  }

  @override
  Future<EventItem> updateEvent(
    String groupId,
    String eventId,
    UpdateEventRequest request,
  ) async {
    final json = await _client.patchJson(
      '/api/groups/$groupId/events/$eventId',
      data: request.toJson(),
    );
    return EventItem.fromJson(json);
  }

  @override
  Future<void> deleteEvent(String groupId, String eventId) async {
    await _client.deleteNoContent('/api/groups/$groupId/events/$eventId');
  }
}

class DemoEventsRepository implements EventsRepository {
  const DemoEventsRepository(this._store);

  final DemoStore _store;

  @override
  Future<List<EventItem>> listEvents(
    String groupId, {
    required String from,
    required String to,
  }) async =>
      _store.listEvents(groupId, from, to);

  @override
  Future<EventItem> getEvent(String groupId, String eventId) async =>
      _store.getEvent(groupId, eventId);

  @override
  Future<EventItem> createEvent(
    String groupId,
    CreateEventRequest request,
  ) async =>
      _store.createEvent(groupId, request);

  @override
  Future<EventItem> updateEvent(
    String groupId,
    String eventId,
    UpdateEventRequest request,
  ) async =>
      _store.updateEvent(groupId, eventId, request);

  @override
  Future<void> deleteEvent(String groupId, String eventId) async =>
      _store.deleteEvent(groupId, eventId);
}

final eventsRepositoryProvider = Provider<EventsRepository>((ref) {
  final config = ref.watch(appConfigProvider);
  if (config.demoMode) {
    return DemoEventsRepository(ref.watch(demoStoreProvider));
  }
  return HttpEventsRepository(ref.watch(apiClientProvider));
});
