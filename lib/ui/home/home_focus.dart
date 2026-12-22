part of 'home_page.dart';

enum _HomeFocus {
  tasks(ValueKey('home-focus-tasks')),
  schedule(ValueKey('home-focus-schedule'));

  const _HomeFocus(this.controlKey);
  final ValueKey<String> controlKey;

  bool includes(String block) => switch (this) {
    tasks => kHomeTaskBlocks.contains(block),
    schedule => kHomeScheduleBlocks.contains(block),
  };
}

class _HomeFocusSelector extends StatelessWidget {
  const _HomeFocusSelector({required this.value, required this.onChanged});

  final _HomeFocus value;
  final ValueChanged<_HomeFocus> onChanged;

  @override
  Widget build(BuildContext context) => ExpressiveSwitch<_HomeFocus>(
    segments: const [
      ButtonSegment(
        value: _HomeFocus.tasks,
        icon: Icon(Icons.task_alt_rounded),
        label: Text('Задания'),
      ),
      ButtonSegment(
        value: _HomeFocus.schedule,
        icon: Icon(Icons.calendar_today_outlined),
        label: Text('Расписание'),
      ),
    ],
    segmentKeys: {
      for (final focus in _HomeFocus.values) focus: focus.controlKey,
    },
    segmentLabels: const {
      _HomeFocus.tasks: 'Режим главной: Задания',
      _HomeFocus.schedule: 'Режим главной: Расписание',
    },
    value: value,
    onChanged: onChanged,
  );
}
