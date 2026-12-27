import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/messages/scheduled_messages.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/nav.dart';
import '../../design/widgets/overlays.dart';

/// "today at 9:30 PM", "tomorrow at 8:00 AM", "Fri 8 Nov at 9:00 AM".
String scheduleLabel(BuildContext context, DateTime t) {
  final now = DateTime.now();
  final time = TimeOfDay.fromDateTime(t).format(context);
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(t.year, t.month, t.day);
  final diff = day.difference(today).inDays;
  if (diff == 0) return 'today at $time';
  if (diff == 1) return 'tomorrow at $time';
  const wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const mo = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${wd[t.weekday - 1]} ${t.day} ${mo[t.month - 1]} at $time';
}

String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// Write a message, pick a date and time, and it is held by the server and
/// sent then. Also used to edit one that has not gone yet.
/// Returns true if something was scheduled or saved.
Future<bool> showScheduleSheet(BuildContext context, String peerId, String name, {String initialText = '', ScheduledMsg? edit}) async {
  final done = await showPxSheet<bool>(context, builder: (ctx) => _ScheduleBody(peerId: peerId, name: name, initialText: initialText, edit: edit));
  return done == true;
}

class _ScheduleBody extends StatefulWidget {
  final String peerId;
  final String name;
  final String initialText;
  final ScheduledMsg? edit;
  const _ScheduleBody({required this.peerId, required this.name, required this.initialText, this.edit});

  @override
  State<_ScheduleBody> createState() => _ScheduleBodyState();
}

class _ScheduleBodyState extends State<_ScheduleBody> {
  late final _text = TextEditingController(text: widget.edit?.text ?? widget.initialText);
  late DateTime _when = widget.edit?.when ?? _nextHour();
  bool _busy = false;
  String? _error;

  static DateTime _nextHour() {
    final n = DateTime.now().add(const Duration(hours: 1));
    return DateTime(n.year, n.month, n.day, n.hour);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    final svc = ScheduledMessages.instance;
    final err = widget.edit == null
        ? await svc.schedule(widget.peerId, _text.text, _when)
        : await svc.change(widget.edit!, text: _text.text, when: _when);
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _busy = false;
        _error = err;
      });
      return;
    }
    Haptics.success();
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final min = DateTime.now().add(const Duration(minutes: 1));
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.xxl),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(widget.edit == null ? 'Schedule a message' : 'Edit scheduled message', style: PxType.title2.copyWith(color: c.label)),
        const SizedBox(height: Space.l),
        PxSection(margin: EdgeInsets.zero, children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.s),
            child: TextField(
              controller: _text,
              minLines: 2,
              maxLines: 5,
              textCapitalization: TextCapitalization.sentences,
              style: PxType.body.copyWith(color: c.label),
              onChanged: (_) => setState(() => _error = null),
              decoration: InputDecoration(border: InputBorder.none, hintText: 'Message to ${widget.name}', hintStyle: PxType.body.copyWith(color: c.tertiaryLabel)),
            ),
          ),
        ]),
        SizedBox(
          height: 190,
          child: CupertinoTheme(
            data: CupertinoThemeData(brightness: c.isDark ? Brightness.dark : Brightness.light, textTheme: CupertinoTextThemeData(dateTimePickerTextStyle: TextStyle(color: c.label, fontSize: 20))),
            child: CupertinoDatePicker(
              mode: CupertinoDatePickerMode.dateAndTime,
              initialDateTime: _when.isBefore(min) ? min : _when,
              minimumDate: min,
              maximumDate: DateTime.now().add(ScheduledMessages.maxAhead),
              use24hFormat: MediaQuery.of(context).alwaysUse24HourFormat,
              onDateTimeChanged: (d) => setState(() {
                _when = d;
                _error = null;
              }),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.s),
          child: Text('Sends ${scheduleLabel(context, _when)}', style: PxType.subhead.copyWith(color: c.secondaryLabel)),
        ),
        if (_error != null) Padding(padding: const EdgeInsets.only(bottom: Space.s), child: Text(_error!, textAlign: TextAlign.center, style: PxType.subhead.copyWith(color: c.destructive))),
        PxButton(widget.edit == null ? 'Schedule' : 'Save', icon: CupertinoIcons.clock_fill, busy: _busy, onPressed: _busy || _text.text.trim().isEmpty ? null : _go),
      ]),
    );
  }
}

/// A slim bar above the message box: "2 scheduled". Tap to see them.
class ScheduledBar extends StatelessWidget {
  final String peerId;
  final String name;
  const ScheduledBar({super.key, required this.peerId, required this.name});

  @override
  Widget build(BuildContext context) {
    final svc = ScheduledMessages.instance;
    return ListenableBuilder(
      listenable: svc,
      builder: (context, _) {
        final n = svc.count(peerId);
        if (n == 0) return const SizedBox.shrink();
        final c = context.px;
        final next = svc.of(peerId).first;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => pushPage(context, ScheduledPage(peerId: peerId, name: name)),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.s),
            color: c.accent.withOpacity(0.1),
            child: Row(children: [
              Icon(CupertinoIcons.clock_fill, size: 16, color: c.accent),
              const SizedBox(width: Space.s),
              Expanded(child: Text(n == 1 ? 'Scheduled for ${scheduleLabel(context, next.when)}' : '$n scheduled, first ${scheduleLabel(context, next.when)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: PxType.footnote.copyWith(color: c.accent, fontWeight: FontWeight.w600))),
              Icon(CupertinoIcons.chevron_right, size: 14, color: c.accent),
            ]),
          ),
        );
      },
    );
  }
}

/// Everything scheduled for one person: change, send now, or delete.
class ScheduledPage extends StatelessWidget {
  final String peerId;
  final String name;
  const ScheduledPage({super.key, required this.peerId, required this.name});

  Future<void> _run(BuildContext context, Future<String?> job, String done) async {
    final err = await job;
    if (context.mounted) showToast(context, err ?? done);
  }

  void _options(BuildContext context, ScheduledMsg m) {
    final svc = ScheduledMessages.instance;
    showActions(context, title: _cap(scheduleLabel(context, m.when)), message: m.text.length > 80 ? '${m.text.substring(0, 80)}...' : m.text, actions: [
      PxAction('Edit message or time', () => showScheduleSheet(context, peerId, name, edit: m), icon: CupertinoIcons.pencil),
      PxAction('Send now', () => _run(context, svc.sendNow(m), 'Sent'), icon: CupertinoIcons.paperplane_fill),
      PxAction('Delete', () async {
        final yes = await showConfirm(context, title: 'Delete this scheduled message?', confirm: 'Delete', destructive: true);
        if (yes && context.mounted) await _run(context, svc.cancel(m), 'Deleted');
      }, icon: CupertinoIcons.trash, destructive: true),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final svc = ScheduledMessages.instance;
    return Scaffold(
      backgroundColor: c.groupedBackground,
      extendBodyBehindAppBar: true,
      appBar: PxTopBar(title: Text('Scheduled for $name')),
      body: ListenableBuilder(
        listenable: svc,
        builder: (context, _) {
          final list = svc.of(peerId);
          return ListView(
            padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top + 52 + Space.xl, bottom: Space.xxxl),
            children: [
              if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(Space.xxl),
                  child: Column(children: [
                    Icon(CupertinoIcons.clock, size: 44, color: c.tertiaryLabel),
                    const SizedBox(height: Space.m),
                    Text('Nothing scheduled', style: PxType.headline.copyWith(color: c.label)),
                  ]),
                )
              else
                PxSection(children: [
                  for (final m in list)
                    PxRow(
                      leading: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(color: c.accent.withOpacity(0.15), shape: BoxShape.circle),
                        child: Icon(CupertinoIcons.clock_fill, size: 18, color: c.accent),
                      ),
                      title: m.text,
                      subtitle: _cap(scheduleLabel(context, m.when)),
                      chevron: true,
                      onTap: () => _options(context, m),
                    ),
                ]),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.page, vertical: Space.m),
                child: PxButton('Schedule another', icon: CupertinoIcons.add, style: PxButtonStyle.tinted, onPressed: () => showScheduleSheet(context, peerId, name)),
              ),
            ],
          );
        },
      ),
    );
  }
}
