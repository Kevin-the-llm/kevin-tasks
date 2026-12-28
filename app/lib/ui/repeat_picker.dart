// The question about how a task repeats.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/days.dart';
import '../data/repeat_rule.dart';
import 'day_words.dart';
import 'form_rows.dart';
import 'look.dart';
import 'pickers.dart';
import 'repeat_words.dart';
import 'widgets.dart';

/// The most that the service takes.
const _highestInterval = 999;
const _highestCount = 9999;

/// The rules that most tasks need, for a task that starts on [start].
List<RepeatRule> listCommonRules(DateTime start) => [
  const RepeatRule(unit: RepeatUnit.day),
  RepeatRule(unit: RepeatUnit.week, weekdays: {start.weekday}),
  if (workdays.contains(start.weekday)) const RepeatRule(unit: RepeatUnit.week, weekdays: workdays),
  ...listMonthlyRules(start),
  const RepeatRule(unit: RepeatUnit.year),
];

/// The ways to repeat every month on the day of [start].
List<RepeatRule> listMonthlyRules(DateTime start) => [
  RepeatRule(unit: RepeatUnit.month, monthDay: start.day),
  if (isLastDay(start)) const RepeatRule(unit: RepeatUnit.month, monthDay: last),
  // A fifth Friday isn't in every month, so "the last" is what people mean.
  if (weekOfMonthOf(start) < 5)
    RepeatRule(
      unit: RepeatUnit.month,
      weekdays: {start.weekday},
      weekOfMonth: weekOfMonthOf(start),
    ),
  if (isInLastWeek(start))
    RepeatRule(unit: RepeatUnit.month, weekdays: {start.weekday}, weekOfMonth: last),
];

/// Asks for a rule of the person's own making. Returns null when they go back.
Future<RepeatRule?> pickRepeatRule(
  BuildContext context,
  DateTime today,
  DateTime start,
  RepeatRule? rule,
) {
  final picker = _RepeatPicker(
    today: today,
    start: start,
    rule: rule ?? RepeatRule(unit: RepeatUnit.week, weekdays: {start.weekday}),
  );
  final isPhone = MediaQuery.sizeOf(context).width < 600;
  return showDialog<RepeatRule>(
    context: context,
    builder: (context) => isPhone
        ? Dialog.fullscreen(
            backgroundColor: context.palette.bg,
            child: SafeArea(child: picker),
          )
        : Dialog(
            backgroundColor: context.palette.bg,
            child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: picker),
          ),
  );
}

/// When a rule stops.
enum _End { never, onDay, afterCount }

class _RepeatPicker extends StatefulWidget {
  const _RepeatPicker({required this.today, required this.start, required this.rule});

  final DateTime today;
  final DateTime start;

  /// What it starts with.
  final RepeatRule rule;

  @override
  State<_RepeatPicker> createState() => _RepeatPickerState();
}

class _RepeatPickerState extends State<_RepeatPicker> {
  late RepeatUnit _unit = widget.rule.unit;
  late final _interval = TextEditingController(text: '${widget.rule.interval}');
  late final _count = TextEditingController(text: '${widget.rule.count ?? 10}');
  late Set<int> _weekdays = _firstWeekdays();
  late final _monthlyRules = listMonthlyRules(widget.start);
  late int _monthlyChoice = _firstMonthlyChoice();
  late _End _end = _firstEnd();
  late DateTime _until = widget.rule.until ?? addMonths(widget.start, 3);

  Set<int> _firstWeekdays() {
    final isWeekly = widget.rule.unit == RepeatUnit.week && widget.rule.weekdays.isNotEmpty;
    return isWeekly ? widget.rule.weekdays : {widget.start.weekday};
  }

  int _firstMonthlyChoice() {
    final words = monthDayWords(widget.rule, widget.start);
    if (widget.rule.unit != RepeatUnit.month) return 0;
    final index = _monthlyRules.indexWhere((rule) => monthDayWords(rule, widget.start) == words);
    return index == -1 ? 0 : index;
  }

  _End _firstEnd() {
    if (widget.rule.until != null) return _End.onDay;
    return widget.rule.count == null ? _End.never : _End.afterCount;
  }

  @override
  void dispose() {
    _interval.dispose();
    _count.dispose();
    super.dispose();
  }

  /// The rule as it is filled in. Null when a number is missing.
  RepeatRule? _makeRule() {
    final interval = int.tryParse(_interval.text) ?? 0;
    final count = int.tryParse(_count.text) ?? 0;
    if (interval < 1 || interval > _highestInterval) return null;
    if (_end == _End.afterCount && (count < 1 || count > _highestCount)) return null;
    final monthlyRule = _unit == RepeatUnit.month ? _monthlyRules[_monthlyChoice] : null;
    return RepeatRule(
      unit: _unit,
      interval: interval,
      weekdays: _unit == RepeatUnit.week ? _weekdays : monthlyRule?.weekdays ?? const {},
      monthDay: monthlyRule?.monthDay,
      weekOfMonth: monthlyRule?.weekOfMonth,
      until: _end == _End.onDay ? _until : null,
      count: _end == _End.afterCount ? count : null,
    );
  }

  void _finish() {
    final rule = _makeRule();
    if (rule == null) {
      showMessage(context, 'Type a number of 1 or more.');
      return;
    }
    Navigator.of(context).pop(rule);
  }

  /// Ticks a weekday, or takes it away. One always stays.
  void _toggleWeekday(int weekday) => setState(() {
    final weekdays = {..._weekdays};
    if (!weekdays.remove(weekday)) weekdays.add(weekday);
    if (weekdays.isNotEmpty) _weekdays = weekdays;
  });

  @override
  Widget build(BuildContext context) {
    final rule = _makeRule();
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          const Text('Repeat', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          FormCard(
            rows: [
              _buildInterval(),
              if (_unit == RepeatUnit.week) _buildWeekdays(),
              if (_unit == RepeatUnit.month) _buildMonthDay(),
              ..._buildEnd(),
            ],
          ),
          Text(
            rule == null ? '' : repeatWords(rule.write(), widget.start),
            style: TextStyle(color: context.palette.soft),
          ),
          OverflowBar(
            alignment: MainAxisAlignment.end,
            spacing: 8,
            children: [
              TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
              FilledButton(onPressed: _finish, child: const Text('Done')),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildInterval() => FormRow(
    hasMarkSpace: false,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          const Text('Every'),
          _NumberField(label: 'How many', controller: _interval, onChanged: () => setState(() {})),
          DropdownButton<RepeatUnit>(
            value: _unit,
            underline: const SizedBox(),
            items: [
              for (final unit in RepeatUnit.values)
                DropdownMenuItem(
                  value: unit,
                  child: Text(_interval.text == '1' ? unit.name : '${unit.name}s'),
                ),
            ],
            onChanged: (unit) => setState(() => _unit = unit!),
          ),
        ],
      ),
    ),
  );

  Widget _buildWeekdays() => FormRow(
    hasMarkSpace: false,
    child: Row(
      children: [
        for (var weekday = DateTime.monday; weekday <= DateTime.sunday; weekday++)
          Expanded(
            child: _WeekdayButton(
              weekday: weekday,
              isPicked: _weekdays.contains(weekday),
              onPressed: _toggleWeekday,
            ),
          ),
      ],
    ),
  );

  Widget _buildMonthDay() => FormChoice<int>(
    hasMarkSpace: false,
    label: 'Day of the month',
    value: _monthlyChoice,
    choices: {
      for (final (index, rule) in _monthlyRules.indexed)
        index: 'On ${monthDayWords(rule, widget.start)}',
    },
    onChanged: (index) => setState(() => _monthlyChoice = index),
  );

  List<Widget> _buildEnd() => [
    FormChoice<_End>(
      hasMarkSpace: false,
      label: 'Ends',
      value: _end,
      choices: const {
        _End.never: 'Never ends',
        _End.onDay: 'Ends on a day',
        _End.afterCount: 'Ends after some times',
      },
      onChanged: (end) => setState(() => _end = end),
    ),
    if (_end == _End.onDay)
      FormRow(
        hasMarkSpace: false,
        label: 'Last day',
        onTap: () async {
          final day = await pickDay(context, _until, widget.today);
          if (day != null) setState(() => _until = day);
        },
        child: Text('${fullDay(_until)} ${_until.year}'),
      ),
    if (_end == _End.afterCount)
      FormRow(
        hasMarkSpace: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            spacing: 12,
            children: [
              const Text('after'),
              _NumberField(
                label: 'How many times',
                controller: _count,
                onChanged: () => setState(() {}),
              ),
              const Text('times'),
            ],
          ),
        ),
      ),
  ];
}

class _NumberField extends StatelessWidget {
  const _NumberField({required this.label, required this.controller, required this.onChanged});

  /// What a screen reader says.
  final String label;
  final TextEditingController controller;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    child: SizedBox(
      width: 72,
      child: TextField(
        controller: controller,
        keyboardType: TextInputType.number,
        textAlign: TextAlign.center,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(4),
        ],
        onChanged: (_) => onChanged(),
        decoration: const InputDecoration(isDense: true, border: OutlineInputBorder()),
      ),
    ),
  );
}

class _WeekdayButton extends StatelessWidget {
  const _WeekdayButton({required this.weekday, required this.isPicked, required this.onPressed});

  final int weekday;
  final bool isPicked;
  final ValueChanged<int> onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final name = weekdayName(weekday);
    return IconButton(
      tooltip: name,
      isSelected: isPicked,
      onPressed: () => onPressed(weekday),
      padding: EdgeInsets.zero,
      icon: Container(
        width: 36,
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isPicked ? palette.accent : palette.bg,
          border: Border.all(color: isPicked ? palette.accent : palette.edge),
          shape: BoxShape.circle,
        ),
        child: Text(
          name[0],
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: isPicked ? palette.onAccent : palette.ink,
          ),
        ),
      ),
    );
  }
}
