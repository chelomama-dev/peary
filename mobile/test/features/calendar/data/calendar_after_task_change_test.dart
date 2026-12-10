import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peary/core/config.dart';
import 'package:peary/core/demo/demo_store.dart';
import 'package:peary/features/calendar/data/calendar_providers.dart';
import 'package:peary/features/me/data/me_repository.dart';
import 'package:peary/features/tasks/data/task_dtos.dart';
import 'package:peary/features/tasks/data/tasks_repository.dart';
import 'package:peary/core/models/patch_field.dart';

/// The calendar keeps the month it loaded while the user is on the tasks tab,
/// so every change to a task must reach it.
void main() {
  final now = DateTime(2026, 11, 29, 12);
  const day = '2026-12-10';
  final key = (groupId: DemoStore.casaGroupId, month: DateTime(2026, 12));

  late ProviderContainer container;

  setUp(() async {
    container = ProviderContainer(
      overrides: [
        appConfigProvider.overrideWithValue(
          const AppConfig(apiBaseUrl: 'http://localhost:5080', demoMode: true),
        ),
        demoStoreProvider.overrideWithValue(DemoStore(now: now)),
      ],
    );
    addTearDown(container.dispose);
    await container.read(meProvider.future);
    await container.read(tasksListProvider.future);
    // Kept alive as the calendar tab is while the tasks tab is in front.
    container.listen(calendarMonthProvider(key), (_, _) {});
  });

  Future<List<String>> titlesOn(String date) async {
    final data = await container.read(calendarMonthProvider(key).future);
    return [for (final task in data.tasksOn(date)) task.title];
  }

  TasksListNotifier tasks() => container.read(tasksListProvider.notifier);

  Future<TaskItem> create() async {
    expect(await titlesOn(day), isNot(contains('Pagar la luz')));
    return tasks().createTask(
      const CreateTaskRequest(title: 'Pagar la luz', dueDate: day),
    );
  }

  test('a created task appears', () async {
    await create();
    expect(await titlesOn(day), contains('Pagar la luz'));
  });

  test('a changed task moves', () async {
    final task = await create();
    await titlesOn(day);
    await tasks().updateTask(
      task.taskId,
      const UpdateTaskRequest(dueDate: PatchField.value('2026-12-11')),
    );
    expect(await titlesOn(day), isNot(contains('Pagar la luz')));
    expect(await titlesOn('2026-12-11'), contains('Pagar la luz'));
  });

  test('a completed and a reopened task show their status', () async {
    final task = await create();
    await titlesOn(day);

    await tasks().completeTask(task.taskId);
    var data = await container.read(calendarMonthProvider(key).future);
    expect(
      data.tasksOn(day).singleWhere((t) => t.taskId == task.taskId).isDone,
      isTrue,
    );

    await tasks().reopenTask(task.taskId);
    data = await container.read(calendarMonthProvider(key).future);
    expect(
      data.tasksOn(day).singleWhere((t) => t.taskId == task.taskId).isDone,
      isFalse,
    );
  });

  test('a deleted task goes away', () async {
    final task = await create();
    expect(await titlesOn(day), contains('Pagar la luz'));
    await tasks().deleteTask(task.taskId);
    expect(await titlesOn(day), isNot(contains('Pagar la luz')));
  });
}
