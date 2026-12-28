import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/cloud/cloud_apps.dart';
import '../../core/cloud/cloud_records.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/nav.dart';
import '../../design/widgets/overlays.dart';
import '../../design/widgets/page.dart';

const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String _time(DateTime d) => '${d.hour % 12 == 0 ? 12 : d.hour % 12}:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'AM' : 'PM'}';
String _date(DateTime d) => '${_days[d.weekday - 1]}, ${d.day} ${_months[d.month - 1].substring(0, 3)}';
bool _same(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

/// Cloud › Calendar.
class CalendarHome extends StatefulWidget {
  final Widget header;
  const CalendarHome({super.key, required this.header});
  @override
  State<CalendarHome> createState() => _CalendarHomeState();
}

class _CalendarHomeState extends State<CalendarHome> {
  DateTime _day = DateTime.now();
  late DateTime _month = DateTime(_day.year, _day.month);
  int _view = 0; // 0 month, 1 week, 2 day, 3 list

  @override
  void initState() {
    super.initState();
    unawaited(CalData.ensureDefaults());
  }

  Future<void> _new([DateTime? at]) async {
    final base = at ?? _day;
    final now = DateTime.now();
    final start = DateTime(base.year, base.month, base.day, _same(base, now) ? now.hour + 1 : 9);
    await pushPage(context, EventPage(start: start), fullscreen: true);
  }

  void _shift(int dir) {
    Haptics.tick();
    setState(() {
      switch (_view) {
        case 0:
          _month = DateTime(_month.year, _month.month + dir);
        case 1:
          _day = _day.add(Duration(days: 7 * dir));
        case 2:
          _day = _day.add(Duration(days: dir));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return ListenableBuilder(
      listenable: CloudApps.cal,
      builder: (context, _) {
        final title = switch (_view) {
          0 => '${_months[_month.month - 1]} ${_month.year}',
          1 || 2 => '${_months[_day.month - 1]} ${_day.year}',
          _ => 'Upcoming',
        };
        return Scaffold(
          backgroundColor: c.groupedBackground,
          appBar: PxTopBar(title: Text(title), back: false, actions: [
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              onPressed: () => setState(() {
                _day = DateTime.now();
                _month = DateTime(_day.year, _day.month);
              }),
              child: const Text('Today'),
            ),
            CupertinoButton(padding: const EdgeInsets.symmetric(horizontal: 6), onPressed: () => pushPage(context, const CalendarsPage()), child: const Icon(CupertinoIcons.square_stack_3d_up)),
            CupertinoButton(key: const ValueKey('cal-new'), padding: const EdgeInsets.only(right: Space.m, left: 4), onPressed: _new, child: const Icon(CupertinoIcons.add)),
          ]),
          body: RefreshIndicator(
            onRefresh: CloudApps.cal.sync,
            child: ListView(padding: const EdgeInsets.only(top: Space.m, bottom: 120), children: [
              widget.header,
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.m),
                child: CupertinoSlidingSegmentedControl<int>(
                  key: const ValueKey('cal-view'),
                  groupValue: _view,
                  children: const {0: Text('Month'), 1: Text('Week'), 2: Text('Day'), 3: Text('List')},
                  onValueChanged: (v) => setState(() => _view = v ?? 0),
                ),
              ),
              GestureDetector(
                onHorizontalDragEnd: _view == 3 ? null : (d) => (d.primaryVelocity ?? 0).abs() > 200 ? _shift((d.primaryVelocity ?? 0) < 0 ? 1 : -1) : null,
                child: switch (_view) {
                  0 => _monthView(c),
                  1 => _weekView(c),
                  2 => _dayView(c),
                  _ => _listView(c),
                },
              ),
            ]),
          ),
        );
      },
    );
  }

  // ── Month ──

  Widget _monthView(PxColors c) {
    final first = DateTime(_month.year, _month.month);
    final lead = first.weekday - 1; // Monday first
    final daysIn = DateTime(_month.year, _month.month + 1, 0).day;
    final cells = ((lead + daysIn) / 7).ceil() * 7;
    final today = DateTime.now();
    return Column(children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.m),
        child: Row(children: [for (final d in _days) Expanded(child: Center(child: Text(d.substring(0, 1), style: PxType.caption.copyWith(color: c.secondaryLabel, fontWeight: FontWeight.w600))))]),
      ),
      const SizedBox(height: 6),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.m),
        child: GridView.count(
          crossAxisCount: 7,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          childAspectRatio: 0.92,
          children: [
            for (var i = 0; i < cells; i++)
              () {
                final day = DateTime(_month.year, _month.month, i - lead + 1);
                final inMonth = day.month == _month.month;
                final on = CalData.on(day);
                final sel = _same(day, _day), isToday = _same(day, today);
                return GestureDetector(
                  key: ValueKey('cal-day-${day.year}-${day.month}-${day.day}'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    Haptics.tick();
                    setState(() {
                      _day = day;
                      if (!inMonth) _month = DateTime(day.year, day.month);
                    });
                  },
                  onDoubleTap: () => _new(day),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Container(
                      width: 34,
                      height: 34,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: sel ? (isToday ? c.destructive : c.label) : Colors.transparent),
                      child: Text('${day.day}',
                          style: PxType.body.copyWith(
                            color: sel ? c.background : (isToday ? c.destructive : (inMonth ? c.label : c.tertiaryLabel)),
                            fontWeight: isToday || sel ? FontWeight.w700 : FontWeight.w400,
                          )),
                    ),
                    const SizedBox(height: 3),
                    SizedBox(
                      height: 6,
                      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        for (final e in on.take(3)) Container(width: 5, height: 5, margin: const EdgeInsets.symmetric(horizontal: 1), decoration: BoxDecoration(color: Color(CalData.colorOf(e.$1.calId)), shape: BoxShape.circle)),
                      ]),
                    ),
                  ]),
                );
              }(),
          ],
        ),
      ),
      Divider(height: Space.l, color: c.separator.withValues(alpha: 0.5)),
      Padding(
        padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.s),
        child: Align(alignment: Alignment.centerLeft, child: Text(_date(_day), style: PxType.headline.copyWith(color: c.label))),
      ),
      _eventsOf(c, _day),
    ]);
  }

  Widget _eventsOf(PxColors c, DateTime day) {
    final list = CalData.on(day);
    if (list.isEmpty) {
      return Padding(padding: const EdgeInsets.symmetric(horizontal: Space.page, vertical: Space.m), child: Text('No events', style: PxType.subhead.copyWith(color: c.secondaryLabel)));
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.page),
      child: Column(children: [for (final e in list) _EventTile(e: e.$1, at: e.$2)]),
    );
  }

  // ── Week ──

  Widget _weekView(PxColors c) {
    final monday = DateTime(_day.year, _day.month, _day.day - (_day.weekday - 1));
    return Column(children: [
      for (var i = 0; i < 7; i++)
        () {
          final d = monday.add(Duration(days: i));
          final list = CalData.on(d);
          final today = _same(d, DateTime.now());
          return Padding(
            padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.m),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                width: 46,
                child: Column(children: [
                  Text(_days[i], style: PxType.caption.copyWith(color: today ? c.destructive : c.secondaryLabel, fontWeight: FontWeight.w600)),
                  Text('${d.day}', style: PxType.title3.copyWith(color: today ? c.destructive : c.label, fontWeight: FontWeight.w700)),
                ]),
              ),
              Expanded(
                child: list.isEmpty
                    ? GestureDetector(
                        onTap: () => _new(d),
                        child: Container(height: 44, alignment: Alignment.centerLeft, child: Text('—', style: PxType.subhead.copyWith(color: c.tertiaryLabel))),
                      )
                    : Column(children: [for (final e in list) _EventTile(e: e.$1, at: e.$2)]),
              ),
            ]),
          );
        }(),
    ]);
  }

  // ── Day ──

  Widget _dayView(PxColors c) {
    final list = CalData.on(_day);
    final allDay = list.where((e) => e.$1.allDay).toList();
    final timed = list.where((e) => !e.$1.allDay).toList();
    const hourH = 56.0;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.s),
        child: Align(alignment: Alignment.centerLeft, child: Text(_date(_day), style: PxType.headline.copyWith(color: c.label))),
      ),
      if (allDay.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(horizontal: Space.page), child: Column(children: [for (final e in allDay) _EventTile(e: e.$1, at: e.$2)])),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.m),
        child: SizedBox(
          height: hourH * 24,
          child: LayoutBuilder(builder: (context, box) {
            return Stack(children: [
              for (var h = 0; h < 24; h++)
                Positioned(
                  top: h * hourH,
                  left: 0,
                  right: 0,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => pushPage(context, EventPage(start: DateTime(_day.year, _day.month, _day.day, h)), fullscreen: true),
                    child: SizedBox(
                      height: hourH,
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        SizedBox(width: 52, child: Text(h == 0 ? '' : '${h % 12 == 0 ? 12 : h % 12} ${h < 12 ? 'AM' : 'PM'}', style: PxType.caption.copyWith(color: c.tertiaryLabel))),
                        Expanded(child: Container(height: 0.5, color: c.separator.withValues(alpha: 0.6))),
                      ]),
                    ),
                  ),
                ),
              for (final e in timed)
                () {
                  final s = e.$2;
                  final dayStart = DateTime(_day.year, _day.month, _day.day);
                  final top = math.max(0.0, s.difference(dayStart).inMinutes / 60 * hourH);
                  final mins = math.max(30, e.$1.length.inMinutes);
                  final col = Color(CalData.colorOf(e.$1.calId));
                  return Positioned(
                    top: top,
                    left: 56,
                    right: 4,
                    height: math.min(hourH * 24 - top, mins / 60 * hourH) - 2,
                    child: GestureDetector(
                      onTap: () => pushPage(context, EventPage(event: e.$1), fullscreen: true),
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(8, 4, 6, 4),
                        decoration: BoxDecoration(color: col.withValues(alpha: 0.22), borderRadius: BorderRadius.circular(8), border: Border(left: BorderSide(color: col, width: 3))),
                        child: Text('${e.$1.title}\n${_time(s)}', maxLines: 3, overflow: TextOverflow.ellipsis, style: PxType.footnote.copyWith(color: c.label, fontWeight: FontWeight.w600)),
                      ),
                    ),
                  );
                }(),
              if (_same(_day, DateTime.now()))
                () {
                  final n = DateTime.now();
                  return Positioned(top: (n.hour + n.minute / 60) * hourH, left: 48, right: 0, child: Row(children: [Container(width: 8, height: 8, decoration: BoxDecoration(color: c.destructive, shape: BoxShape.circle)), Expanded(child: Container(height: 1.5, color: c.destructive))]));
                }(),
            ]);
          }),
        ),
      ),
    ]);
  }

  // ── List ──

  Widget _listView(PxColors c) {
    final from = DateTime.now();
    final start = DateTime(from.year, from.month, from.day);
    final out = <Widget>[];
    for (var i = 0; i < 90; i++) {
      final d = start.add(Duration(days: i));
      final list = CalData.on(d);
      if (list.isEmpty) continue;
      out.add(Padding(
        padding: const EdgeInsets.fromLTRB(Space.page, Space.m, Space.page, Space.xs),
        child: Text(i == 0 ? 'Today' : (i == 1 ? 'Tomorrow' : _date(d)), style: PxType.subhead.copyWith(color: i == 0 ? c.destructive : c.secondaryLabel, fontWeight: FontWeight.w700)),
      ));
      out.add(Padding(padding: const EdgeInsets.symmetric(horizontal: Space.page), child: Column(children: [for (final e in list) _EventTile(e: e.$1, at: e.$2)])));
    }
    if (out.isEmpty) {
      out.add(Padding(
        padding: const EdgeInsets.only(top: 80),
        child: Column(children: [
          Icon(CupertinoIcons.calendar, size: 48, color: c.tertiaryLabel),
          const SizedBox(height: Space.s),
          Text('Nothing coming up', style: PxType.body.copyWith(color: c.secondaryLabel)),
        ]),
      ));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: out);
  }
}

class _EventTile extends StatelessWidget {
  final CalEvent e;
  final DateTime at;
  const _EventTile({required this.e, required this.at});
  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final col = Color(CalData.colorOf(e.calId));
    return GestureDetector(
      onTap: () => pushPage(context, EventPage(event: e), fullscreen: true),
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.fromLTRB(Space.m, 10, Space.m, 10),
        decoration: BoxDecoration(color: c.cell, borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          Container(width: 4, height: 34, decoration: BoxDecoration(color: col, borderRadius: BorderRadius.circular(2))),
          const SizedBox(width: Space.m),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(e.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: PxType.body.copyWith(color: c.label, fontWeight: FontWeight.w600)),
              Text(
                [if (!e.allDay) '${_time(at)} – ${_time(at.add(e.length))}' else 'All day', if (e.place.isNotEmpty) e.place].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: PxType.footnote.copyWith(color: c.secondaryLabel),
              ),
            ]),
          ),
          if (e.repeat.isNotEmpty) Icon(CupertinoIcons.repeat, size: 14, color: c.tertiaryLabel),
        ]),
      ),
    );
  }
}

/// Adding or changing an event.
class EventPage extends StatefulWidget {
  final CalEvent? event;
  final DateTime? start;
  const EventPage({super.key, this.event, this.start});
  @override
  State<EventPage> createState() => _EventPageState();
}

class _EventPageState extends State<EventPage> {
  late final Map<String, dynamic> _j;
  late final TextEditingController _title, _place, _notes;

  @override
  void initState() {
    super.initState();
    final e = widget.event;
    if (e != null) {
      _j = Map<String, dynamic>.from(e.j);
    } else {
      final s = widget.start ?? DateTime.now();
      final cals = CalData.calendars();
      _j = {
        'id': CloudRecords.newId(),
        't': 'ev',
        'title': '',
        'start': s.millisecondsSinceEpoch,
        'end': s.add(const Duration(hours: 1)).millisecondsSinceEpoch,
        'calId': cals.isEmpty ? 'cal-personal-0001' : cals.firstWhere((c) => c.name == 'Personal', orElse: () => cals.first).id,
        'rem': [15],
      };
    }
    _title = TextEditingController(text: _j['title'] as String? ?? '');
    _place = TextEditingController(text: _j['place'] as String? ?? '');
    _notes = TextEditingController(text: _j['notes'] as String? ?? '');
  }

  @override
  void dispose() {
    _title.dispose();
    _place.dispose();
    _notes.dispose();
    super.dispose();
  }

  CalEvent get _e => CalEvent(_j);

  Future<void> _save() async {
    _j['title'] = _title.text.trim();
    _j['place'] = _place.text.trim();
    _j['notes'] = _notes.text.trim();
    if ((_j['title'] as String).isEmpty) {
      showToast(context, 'Add a title');
      return;
    }
    if (_e.end.isBefore(_e.start)) _j['end'] = _j['start'];
    await CloudApps.cal.put(_j);
    Haptics.success();
    if (mounted) Navigator.pop(context);
  }

  Future<DateTime?> _pick(DateTime initial, {required bool date}) async {
    var v = initial;
    final ok = await showCupertinoModalPopup<bool>(
      context: context,
      builder: (ctx) => Container(
        height: 300,
        color: ctx.px.groupedBackground,
        child: Column(children: [
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [CupertinoButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Done'))]),
          Expanded(child: CupertinoDatePicker(initialDateTime: initial, mode: date ? CupertinoDatePickerMode.date : CupertinoDatePickerMode.dateAndTime, minuteInterval: 1, onDateTimeChanged: (d) => v = d)),
        ]),
      ),
    );
    return ok == true ? v : null;
  }

  static const _repeats = {'': 'Never', 'daily': 'Every day', 'weekly': 'Every week', 'monthly': 'Every month', 'yearly': 'Every year'};
  static const _alerts = {-1: 'None', 0: 'At time of event', 5: '5 minutes before', 15: '15 minutes before', 30: '30 minutes before', 60: '1 hour before', 1440: '1 day before'};

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final e = _e;
    final cals = CalData.calendars();
    final cal = cals.where((x) => x.id == e.calId).firstOrNull;
    final rem = e.reminders.isEmpty ? -1 : e.reminders.first;
    return PxListPage(
      title: widget.event == null ? 'New event' : 'Event',
      actions: [CupertinoButton(key: const ValueKey('event-save'), padding: const EdgeInsets.only(right: Space.m), onPressed: _save, child: const Text('Save', style: TextStyle(fontWeight: FontWeight.w600)))],
      children: [
        PxSection(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: 4),
            child: CupertinoTextField(key: const ValueKey('event-title'), controller: _title, placeholder: 'Title', decoration: null, padding: const EdgeInsets.symmetric(vertical: 10), style: PxType.body.copyWith(color: c.label), textCapitalization: TextCapitalization.sentences, autofocus: widget.event == null),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: 4),
            child: CupertinoTextField(controller: _place, placeholder: 'Place', decoration: null, padding: const EdgeInsets.symmetric(vertical: 10), style: PxType.body.copyWith(color: c.label)),
          ),
        ]),
        PxSection(children: [
          PxSwitchRow(title: 'All day', value: e.allDay, onChanged: (v) => setState(() {
                _j['all'] = v;
                if (v) {
                  final s = DateTime(e.start.year, e.start.month, e.start.day);
                  _j['start'] = s.millisecondsSinceEpoch;
                  _j['end'] = s.add(const Duration(days: 1)).millisecondsSinceEpoch;
                }
              })),
          PxRow(title: 'Starts', value: e.allDay ? _date(e.start) : '${_date(e.start)}  ${_time(e.start)}', onTap: () async {
            final d = await _pick(e.start, date: e.allDay);
            if (d == null) return;
            final len = e.length;
            setState(() {
              _j['start'] = d.millisecondsSinceEpoch;
              _j['end'] = d.add(e.allDay ? const Duration(days: 1) : len).millisecondsSinceEpoch;
            });
          }),
          if (!e.allDay)
            PxRow(title: 'Ends', value: '${_date(e.end)}  ${_time(e.end)}', onTap: () async {
              final d = await _pick(e.end, date: false);
              if (d != null) setState(() => _j['end'] = (d.isBefore(e.start) ? e.start : d).millisecondsSinceEpoch);
            }),
        ]),
        PxSection(children: [
          PxRow(title: 'Repeat', value: _repeats[e.repeat], chevron: true, onTap: () => showActions(context, actions: [for (final r in _repeats.entries) PxAction(r.value, () => setState(() => _j['rep'] = r.key))])),
          PxRow(title: 'Calendar', value: cal?.name ?? 'Personal', chevron: true, onTap: () => showActions(context, actions: [
                for (final x in cals)
                  PxAction(x.name, () => setState(() {
                        _j['calId'] = x.id;
                        if (x.name == 'Birthdays') {
                          _j['rep'] = 'yearly';
                          _j['all'] = true;
                        }
                      })),
              ])),
          PxRow(title: 'Alert', value: _alerts[rem] ?? '$rem minutes before', chevron: true, onTap: () => showActions(context, actions: [for (final a in _alerts.entries) PxAction(a.value, () => setState(() => _j['rem'] = a.key < 0 ? <int>[] : [a.key]))])),
        ]),
        PxSection(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: 4),
            child: CupertinoTextField(controller: _notes, placeholder: 'Notes', decoration: null, minLines: 3, maxLines: 8, padding: const EdgeInsets.symmetric(vertical: 10), style: PxType.body.copyWith(color: c.label)),
          ),
        ]),
        if (widget.event != null)
          PxSection(children: [
            PxRow(title: 'Delete event', destructive: true, onTap: () async {
              final ok = await showConfirm(context, title: 'Delete this event?', confirm: 'Delete', destructive: true);
              if (!ok) return;
              await CloudApps.cal.remove(e.id);
              if (context.mounted) Navigator.pop(context);
            }),
          ]),
      ],
    );
  }
}

/// The calendars (each a colour).
class CalendarsPage extends StatelessWidget {
  const CalendarsPage({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: CloudApps.cal,
        builder: (context, _) {
          final cals = CalData.calendars();
          return PxListPage(title: 'Calendars', children: [
            PxSection(children: [
              for (final x in cals)
                PxRow(
                  leading: Container(width: 14, height: 14, decoration: BoxDecoration(color: Color(x.color), shape: BoxShape.circle)),
                  title: x.name,
                  chevron: true,
                  onTap: () => showActions(context, title: x.name, actions: [
                    PxAction('Rename', () async {
                      final v = await showTextInput(context, title: 'Name', initial: x.name, maxLength: 40);
                      if (v != null && v.trim().isNotEmpty) await CloudApps.cal.put({...x.j, 'name': v.trim()});
                    }),
                    PxAction('Colour', () => showActions(context, actions: [
                          for (var i = 0; i < calColors.length; i++) PxAction(['Blue', 'Green', 'Orange', 'Red', 'Purple', 'Teal', 'Yellow', 'Grey'][i], () => CloudApps.cal.put({...x.j, 'col': calColors[i]})),
                        ])),
                    if (cals.length > 1)
                      PxAction('Delete', () async {
                        final ok = await showConfirm(context, title: 'Delete ${x.name}?', message: 'Its events go too.', confirm: 'Delete', destructive: true);
                        if (!ok) return;
                        for (final ev in CalData.events().where((e) => e.calId == x.id)) {
                          await CloudApps.cal.remove(ev.id);
                        }
                        await CloudApps.cal.remove(x.id);
                      }, destructive: true),
                  ]),
                ),
              PxRow(title: 'New calendar', accentTitle: true, onTap: () async {
                final v = await showTextInput(context, title: 'New calendar', placeholder: 'Name', confirm: 'Add', maxLength: 40);
                if (v != null && v.trim().isNotEmpty) await CloudApps.cal.put({'id': CloudRecords.newId(), 't': 'cal', 'name': v.trim(), 'col': calColors[cals.length % calColors.length]});
              }),
            ]),
          ]);
        },
      );
}
