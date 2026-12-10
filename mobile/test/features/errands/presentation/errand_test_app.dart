import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peary/core/demo/demo_store.dart';
import 'package:peary/features/errands/data/errand_dtos.dart';
import 'package:peary/features/errands/data/errands_repository.dart';
import 'package:peary/features/errands/presentation/errand_form_screen.dart';
import 'package:peary/features/errands/presentation/errands_screen.dart';

import '../../calendar/presentation/calendar_test_app.dart';

export '../../calendar/presentation/calendar_test_app.dart'
    show kTestNow, usePhoneScreen;

const dentistId = '4a5b6c7d-8e9f-4a0b-9c1d-2e3f4a5b6c7d';

/// The demo errands repository, recording what is sent and able to fail or
/// answer something else on demand.
class RecordingErrandsRepository extends DemoErrandsRepository {
  RecordingErrandsRepository(super.store);

  final List<Map<String, dynamic>> created = [];
  final List<Map<String, dynamic>> updated = [];
  final List<String> calls = [];

  Object? failListWith;
  Object? failSaveWith;
  Object? failCompleteWith;
  Future<ErrandsPage> Function(String? cursor)? onList;
  Errand Function(Errand errand)? onGet;

  @override
  Future<ErrandsPage> listErrands(
    String groupId, {
    ErrandStatusFilter status = ErrandStatusFilter.open,
    String? assignee,
    ErrandCategory? category,
    String? from,
    String? to,
    String? cursor,
    int limit = 50,
  }) async {
    if (failListWith case final error?) throw error;
    if (onList case final answer?) return answer(cursor);
    return super.listErrands(
      groupId,
      status: status,
      assignee: assignee,
      category: category,
      from: from,
      to: to,
      cursor: cursor,
      limit: limit,
    );
  }

  @override
  Future<Errand> getErrand(String groupId, String errandId) async {
    final errand = await super.getErrand(groupId, errandId);
    return onGet?.call(errand) ?? errand;
  }

  @override
  Future<Errand> createErrand(
    String groupId,
    CreateErrandRequest request,
  ) async {
    if (failSaveWith case final error?) throw error;
    created.add(request.toJson());
    return super.createErrand(groupId, request);
  }

  @override
  Future<Errand> updateErrand(
    String groupId,
    String errandId,
    UpdateErrandRequest request,
  ) async {
    if (failSaveWith case final error?) throw error;
    updated.add(request.toJson());
    calls.add('update');
    return super.updateErrand(groupId, errandId, request);
  }

  @override
  Future<CompleteErrandResponse> completeErrand(
    String groupId,
    String errandId,
  ) async {
    if (failCompleteWith case final error?) throw error;
    calls.add('complete');
    return super.completeErrand(groupId, errandId);
  }

  @override
  Future<void> deleteErrand(String groupId, String errandId) async {
    calls.add('delete');
    return super.deleteErrand(groupId, errandId);
  }
}

/// The errands list, with the form over it, in demo mode on [location].
Widget buildErrandsTestApp({
  required DemoStore store,
  required ErrandsRepository errands,
  String location = '/errands',
  DateTime Function()? clock,
  ThemeData? theme,
  List<Override> overrides = const [],
}) => buildCalendarTestApp(
  store: store,
  initialLocation: location,
  theme: theme,
  overrides: [
    errandsRepositoryProvider.overrideWithValue(errands),
    ...overrides,
  ],
  routes: [
    GoRoute(
      path: '/errands',
      builder: (_, _) =>
          ErrandsScreen(now: clock == null ? kTestNow : null, clock: clock),
      routes: [
        GoRoute(
          path: 'new',
          builder: (_, state) => ErrandFormScreen(
            initialDate: state.uri.queryParameters['date'],
            now: kTestNow,
          ),
        ),
        GoRoute(
          path: ':errandId',
          builder: (_, state) => ErrandFormScreen(
            errandId: state.pathParameters['errandId'],
            now: kTestNow,
          ),
        ),
      ],
    ),
  ],
);

/// Scrolls to [finder] in the screen on top and taps it.
Future<void> scrollAndTap(WidgetTester tester, Finder finder) async {
  // A focused field would scroll itself back into view.
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}
