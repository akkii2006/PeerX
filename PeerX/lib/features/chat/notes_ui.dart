import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../core/notes/notes.dart';
import '../../core/calls/fake_calls.dart';
import '../../data/db/database.dart';
import '../../design/haptics.dart';
import '../../design/tokens.dart';
import '../../design/widgets/controls.dart';
import '../../design/widgets/lists.dart';
import '../../design/widgets/nav.dart';
import '../../design/widgets/overlays.dart';
import '../../design/widgets/page.dart';
import 'scheduled_ui.dart' show scheduleLabel;

String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

const _orange = Color(0xFFFF9500);
const _teal = Color(0xFF30B0C7);
const _green = Color(0xFF34C759);

// ── Picking a time ────────────────────────────────────────────────────────────

/// The quick choices: in an hour, tonight at 8, tomorrow at 9.
List<(String, DateTime)> quickTimes([DateTime? from]) {
  final now = from ?? DateTime.now();
  final hour = now.add(const Duration(hours: 1));
  final tonight = DateTime(now.year, now.month, now.day, 20);
  final tomorrow = DateTime(now.year, now.month, now.day + 1, 9);
  return [
    ('In 1 hour', DateTime(hour.year, hour.month, hour.day, hour.hour, hour.minute)),
    if (tonight.difference(now).inMinutes >= 30) ('Tonight', tonight),
    ('Tomorrow', tomorrow),
  ];
}

class _TimePicker extends StatelessWidget {
  final DateTime when;
  final ValueChanged<DateTime> onChanged;
  const _TimePicker({required this.when, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final min = DateTime.now().add(const Duration(minutes: 1));
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Wrap(spacing: Space.s, runSpacing: Space.s, alignment: WrapAlignment.center, children: [
        for (final (label, t) in quickTimes())
          GestureDetector(
            onTap: () {
              Haptics.tick();
              onChanged(t);
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.s),
              decoration: BoxDecoration(
                color: _sameMinute(t, when) ? c.accent : c.fill,
                borderRadius: BorderRadius.circular(100),
              ),
              child: Text(label, style: PxType.subhead.copyWith(color: _sameMinute(t, when) ? c.onAccent : c.label, fontWeight: FontWeight.w600)),
            ),
          ),
      ]),
      SizedBox(
        height: 170,
        child: CupertinoTheme(
          data: CupertinoThemeData(brightness: c.isDark ? Brightness.dark : Brightness.light, textTheme: CupertinoTextThemeData(dateTimePickerTextStyle: TextStyle(color: c.label, fontSize: 20))),
          child: CupertinoDatePicker(
            key: ValueKey(when.millisecondsSinceEpoch ~/ 60000),
            mode: CupertinoDatePickerMode.dateAndTime,
            initialDateTime: when.isBefore(min) ? min : when,
            minimumDate: min.subtract(const Duration(minutes: 1)),
            use24hFormat: MediaQuery.of(context).alwaysUse24HourFormat,
            onDateTimeChanged: onChanged,
          ),
        ),
      ),
    ]);
  }

  static bool _sameMinute(DateTime a, DateTime b) => a.millisecondsSinceEpoch ~/ 60000 == b.millisecondsSinceEpoch ~/ 60000;
}

// ── Reminder sheet ────────────────────────────────────────────────────────────

/// Write what to be reminded of and pick when. With [edit], changes an
/// existing one. Returns true if one was saved.
Future<bool> showReminderSheet(BuildContext context, {String initialText = '', String? messageId, Note? edit}) async {
  final r = await showPxSheet<bool>(context, builder: (_) => _ReminderBody(initialText: initialText, messageId: messageId, edit: edit));
  return r == true;
}

class _ReminderBody extends StatefulWidget {
  final String initialText;
  final String? messageId;
  final Note? edit;
  const _ReminderBody({required this.initialText, this.messageId, this.edit});

  @override
  State<_ReminderBody> createState() => _ReminderBodyState();
}

class _ReminderBodyState extends State<_ReminderBody> {
  late final _text = TextEditingController(text: widget.edit?.title ?? widget.initialText);
  late DateTime _when = widget.edit?.when ?? quickTimes().first.$2;
  bool _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final t = _text.text.trim();
    if (t.isEmpty || _busy) return;
    if (_when.isBefore(DateTime.now())) {
      showToast(context, 'Pick a time later than now');
      return;
    }
    setState(() => _busy = true);
    final at = _when.millisecondsSinceEpoch;
    if (widget.edit != null && widget.messageId != null) {
      await Notes.save(widget.messageId!, widget.edit!.copy(title: t, at: at, done: false));
    } else {
      await Notes.add(Note(kind: 'r', title: t, at: at));
    }
    Haptics.success();
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.xxl),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(widget.edit == null ? 'Reminder' : 'Edit reminder', style: PxType.title2.copyWith(color: c.label)),
        const SizedBox(height: Space.l),
        PxSection(margin: EdgeInsets.zero, children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.s),
            child: TextField(
              key: const ValueKey('reminder-text'),
              controller: _text,
              autofocus: widget.initialText.isEmpty && widget.edit == null,
              minLines: 1,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              style: PxType.body.copyWith(color: c.label),
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(border: InputBorder.none, hintText: 'Remind me to...', hintStyle: PxType.body.copyWith(color: c.tertiaryLabel)),
            ),
          ),
        ]),
        const SizedBox(height: Space.m),
        _TimePicker(when: _when, onChanged: (d) => setState(() => _when = d)),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.s),
          child: Text(_cap(scheduleLabel(context, _when)), style: PxType.subhead.copyWith(color: c.secondaryLabel)),
        ),
        PxButton('Save', key: const ValueKey('reminder-save'), icon: CupertinoIcons.bell_fill, busy: _busy, onPressed: _text.text.trim().isEmpty || _busy ? null : _save),
      ]),
    );
  }
}

// ── Call me ───────────────────────────────────────────────────────────────────

/// "Call me": pick when and who it's from. Returns true if one was set up.
Future<bool> showCallMeSheet(BuildContext context) async {
  final r = await showPxSheet<bool>(context, builder: (_) => const _CallMeBody());
  return r == true;
}

class _CallMeBody extends StatefulWidget {
  const _CallMeBody();
  @override
  State<_CallMeBody> createState() => _CallMeBodyState();
}

class _CallMeBodyState extends State<_CallMeBody> {
  final _name = TextEditingController(text: 'PeerX');
  DateTime? _when;
  Duration? _soon = const Duration(seconds: 30);
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  DateTime get _at => _soon != null ? DateTime.now().add(_soon!) : (_when ?? DateTime.now());

  Future<void> _go() async {
    if (_busy) return;
    setState(() => _busy = true);
    final err = await FakeCalls.schedule(_name.text, _at);
    if (!mounted) return;
    setState(() => _busy = false);
    if (err != null) {
      showToast(context, err);
      return;
    }
    Haptics.success();
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    Widget chip(String label, Duration? d) {
      final on = _soon == d && (d != null || _when != null);
      return GestureDetector(
        key: ValueKey('callme-$label'),
        onTap: () {
          Haptics.tick();
          setState(() {
            _soon = d;
            if (d == null) _when ??= DateTime.now().add(const Duration(minutes: 10));
          });
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.s),
          decoration: BoxDecoration(color: on ? c.accent : c.fill, borderRadius: BorderRadius.circular(100)),
          child: Text(label, style: PxType.subhead.copyWith(color: on ? c.onAccent : c.label, fontWeight: FontWeight.w600)),
        ),
      );
    }

    final min = DateTime.now().add(const Duration(minutes: 1));
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.xxl),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('Call me', style: PxType.title2.copyWith(color: c.label)),
        const SizedBox(height: Space.l),
        PxSection(margin: EdgeInsets.zero, children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.xs),
            child: Row(children: [
              Text('From', style: PxType.body.copyWith(color: c.secondaryLabel)),
              const SizedBox(width: Space.m),
              Expanded(
                child: TextField(
                  key: const ValueKey('callme-name'),
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  style: PxType.body.copyWith(color: c.label),
                  decoration: InputDecoration(border: InputBorder.none, hintText: 'PeerX', hintStyle: PxType.body.copyWith(color: c.tertiaryLabel)),
                ),
              ),
            ]),
          ),
        ]),
        const SizedBox(height: Space.m),
        Wrap(spacing: Space.s, alignment: WrapAlignment.center, children: [
          chip('In 30 sec', const Duration(seconds: 30)),
          chip('In 2 min', const Duration(minutes: 2)),
          chip('Pick a time', null),
        ]),
        if (_soon == null && _when != null)
          SizedBox(
            height: 170,
            child: CupertinoTheme(
              data: CupertinoThemeData(brightness: c.isDark ? Brightness.dark : Brightness.light, textTheme: CupertinoTextThemeData(dateTimePickerTextStyle: TextStyle(color: c.label, fontSize: 20))),
              child: CupertinoDatePicker(
                mode: CupertinoDatePickerMode.dateAndTime,
                initialDateTime: _when!.isBefore(min) ? min : _when,
                minimumDate: min.subtract(const Duration(minutes: 1)),
                use24hFormat: MediaQuery.of(context).alwaysUse24HourFormat,
                onDateTimeChanged: (d) => setState(() => _when = d),
              ),
            ),
          ),
        const SizedBox(height: Space.m),
        PxButton(
          _soon == null ? 'Call me ${scheduleLabel(context, _at)}' : 'Call me in ${_soon!.inSeconds < 60 ? '${_soon!.inSeconds} seconds' : '${_soon!.inMinutes} minutes'}',
          key: const ValueKey('callme-go'),
          icon: CupertinoIcons.phone_fill,
          busy: _busy,
          onPressed: _busy ? null : _go,
        ),
      ]),
    );
  }
}

// ── Checklist editor ──────────────────────────────────────────────────────────

/// Makes a new checklist, or changes one ([messageId] and [edit]).
Future<bool> openChecklist(BuildContext context, {String? messageId, Note? edit, String initialTitle = ''}) async =>
    await pushPage<bool>(context, ChecklistPage(messageId: messageId, edit: edit, initialTitle: initialTitle), fullscreen: true) == true;

class ChecklistPage extends StatefulWidget {
  final String? messageId;
  final Note? edit;
  final String initialTitle;
  const ChecklistPage({super.key, this.messageId, this.edit, this.initialTitle = ''});

  @override
  State<ChecklistPage> createState() => _ChecklistPageState();
}

class _ChecklistPageState extends State<ChecklistPage> {
  late final _title = TextEditingController(text: widget.edit?.title ?? widget.initialTitle);
  late final List<TextEditingController> _items = [
    for (final i in widget.edit?.items ?? const <NoteItem>[]) TextEditingController(text: i.text),
  ];
  late final List<bool> _done = [for (final i in widget.edit?.items ?? const <NoteItem>[]) i.done];
  late final List<FocusNode> _focus = [for (final _ in _items) FocusNode()];
  late DateTime? _when = widget.edit?.when;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (_items.isEmpty) _addItem(focus: false);
  }

  @override
  void dispose() {
    _title.dispose();
    for (final t in _items) {
      t.dispose();
    }
    for (final f in _focus) {
      f.dispose();
    }
    super.dispose();
  }

  void _addItem({bool focus = true, int? at}) {
    final i = at ?? _items.length;
    final f = FocusNode();
    setState(() {
      _items.insert(i, TextEditingController());
      _done.insert(i, false);
      _focus.insert(i, f);
    });
    if (focus) WidgetsBinding.instance.addPostFrameCallback((_) => f.requestFocus());
  }

  void _removeItem(int i) {
    setState(() {
      _items.removeAt(i).dispose();
      _done.removeAt(i);
      _focus.removeAt(i).dispose();
    });
  }

  List<NoteItem> get _clean => [
        for (var i = 0; i < _items.length; i++)
          if (_items[i].text.trim().isNotEmpty) NoteItem(_items[i].text.trim(), done: _done[i]),
      ];

  bool get _canSave => _title.text.trim().isNotEmpty || _clean.isNotEmpty;

  Future<void> _save() async {
    if (!_canSave || _busy) return;
    final when = _when;
    if (when != null && when.isBefore(DateTime.now()) && when != widget.edit?.when) {
      showToast(context, 'Pick a reminder time later than now');
      return;
    }
    setState(() => _busy = true);
    final n = Note(kind: 'c', title: _title.text.trim(), items: _clean, at: when?.millisecondsSinceEpoch ?? 0, done: false);
    if (widget.messageId != null) {
      await Notes.save(widget.messageId!, n);
    } else {
      await Notes.add(n);
    }
    Haptics.success();
    if (mounted) Navigator.pop(context, true);
  }

  Future<void> _pickTime() async {
    var picked = _when ?? quickTimes().first.$2;
    final ok = await showPxSheet<bool>(context, builder: (ctx) {
      final c = ctx.px;
      return StatefulBuilder(builder: (ctx, set) => Padding(
            padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.xxl),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('Remind me', style: PxType.title2.copyWith(color: c.label)),
              const SizedBox(height: Space.l),
              _TimePicker(when: picked, onChanged: (d) => set(() => picked = d)),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.s),
                child: Text(_cap(scheduleLabel(ctx, picked)), style: PxType.subhead.copyWith(color: c.secondaryLabel)),
              ),
              PxButton('Done', onPressed: () => Navigator.pop(ctx, true)),
            ]),
          ));
    });
    if (ok == true && mounted) setState(() => _when = picked);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return Scaffold(
      backgroundColor: c.groupedBackground,
      appBar: AppBar(
        backgroundColor: c.groupedBackground,
        elevation: 0,
        leadingWidth: 90,
        leading: CupertinoButton(
          onPressed: () => Navigator.pop(context),
          child: Text('Cancel', style: PxType.body.copyWith(color: c.accent)),
        ),
        title: Text(widget.edit == null ? 'Checklist' : 'Edit checklist', style: PxType.headline.copyWith(color: c.label)),
        centerTitle: true,
        actions: [
          CupertinoButton(
            key: const ValueKey('checklist-save'),
            onPressed: _canSave && !_busy ? _save : null,
            child: Text('Save', style: PxType.body.copyWith(color: _canSave ? c.accent : c.tertiaryLabel, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(top: Space.m, bottom: Space.xxxl),
        children: [
          PxSection(children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.xs),
              child: TextField(
                key: const ValueKey('checklist-title'),
                controller: _title,
                autofocus: widget.edit == null && widget.initialTitle.isEmpty,
                textCapitalization: TextCapitalization.sentences,
                style: PxType.title3.copyWith(color: c.label, fontWeight: FontWeight.w600),
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _focus.isNotEmpty ? _focus.first.requestFocus() : _addItem(),
                decoration: InputDecoration(border: InputBorder.none, hintText: 'Title', hintStyle: PxType.title3.copyWith(color: c.tertiaryLabel)),
              ),
            ),
          ]),
          PxSection(children: [
            for (var i = 0; i < _items.length; i++)
              Padding(
                key: ObjectKey(_items[i]),
                padding: const EdgeInsets.only(left: Space.m, right: Space.xs),
                child: Row(children: [
                  GestureDetector(
                    onTap: () {
                      Haptics.tick();
                      setState(() => _done[i] = !_done[i]);
                    },
                    child: Padding(padding: const EdgeInsets.all(Space.xs), child: _Tick(done: _done[i], color: c.accent)),
                  ),
                  const SizedBox(width: Space.s),
                  Expanded(
                    child: TextField(
                      key: ValueKey('checklist-item-$i'),
                      controller: _items[i],
                      focusNode: _focus[i],
                      textCapitalization: TextCapitalization.sentences,
                      textInputAction: TextInputAction.next,
                      style: PxType.body.copyWith(color: c.label),
                      onChanged: (_) => setState(() {}),
                      onSubmitted: (_) => _addItem(at: i + 1),
                      decoration: InputDecoration(border: InputBorder.none, hintText: 'Item', hintStyle: PxType.body.copyWith(color: c.tertiaryLabel)),
                    ),
                  ),
                  if (_items.length > 1)
                    CupertinoButton(
                      padding: const EdgeInsets.all(Space.xs),
                      minSize: 30,
                      onPressed: () => _removeItem(i),
                      child: Icon(CupertinoIcons.minus_circle_fill, size: 20, color: c.tertiaryLabel),
                    ),
                ]),
              ),
            PxRow(
              leading: Icon(CupertinoIcons.add_circled_solid, color: c.accent),
              title: 'Add item',
              accentTitle: true,
              onTap: () => _addItem(),
            ),
          ]),
          PxSection(children: [
            PxRow(
              leading: PxRowIcon(CupertinoIcons.bell_fill, _orange),
              title: 'Remind me',
              value: _when == null ? 'Off' : _cap(scheduleLabel(context, _when!)),
              onTap: _pickTime,
              chevron: true,
            ),
            if (_when != null)
              PxRow(title: 'No reminder', destructive: true, onTap: () => setState(() => _when = null)),
          ]),
        ],
      ),
    );
  }
}

class _Tick extends StatelessWidget {
  final bool done;
  final Color color;
  final double size;
  const _Tick({required this.done, required this.color, this.size = 22});

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return AnimatedContainer(
      duration: Motion.fast,
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: done ? color : Colors.transparent,
        shape: BoxShape.circle,
        border: Border.all(color: done ? color : c.tertiaryLabel, width: 1.6),
      ),
      child: done ? Icon(CupertinoIcons.checkmark, size: size * 0.6, color: Colors.white) : null,
    );
  }
}

// ── In the chat ───────────────────────────────────────────────────────────────

/// A reminder or checklist in my own chat. Tick things off right here.
class NoteCard extends StatelessWidget {
  final Message message;
  final Note note;
  final GlobalKey? cardKey;
  final void Function(GlobalKey key)? onLongPress;
  const NoteCard({super.key, required this.message, required this.note, this.cardKey, this.onLongPress});

  Future<void> _toggleDone() async {
    Haptics.tick();
    await Notes.save(message.messageId, note.copy(done: !note.done));
  }

  Future<void> _toggleItem(int i) async {
    Haptics.tick();
    final items = [...note.items];
    items[i] = items[i].toggled();
    await Notes.save(message.messageId, note.copy(items: items));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    final n = note;
    final overdue = n.pending && n.at < DateTime.now().millisecondsSinceEpoch;
    final tint = n.isChecklist ? _teal : (n.isCall ? _green : _orange);
    final key = cardKey ?? GlobalKey();
    Widget when() => Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(n.finished ? CupertinoIcons.bell_slash : CupertinoIcons.bell_fill, size: 12, color: overdue ? c.destructive : c.secondaryLabel),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              _cap(scheduleLabel(context, n.when!)),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: PxType.caption.copyWith(color: overdue ? c.destructive : c.secondaryLabel, fontWeight: FontWeight.w600, decoration: n.finished ? TextDecoration.lineThrough : null),
            ),
          ),
        ]);

    final Widget body;
    if (n.isCall) {
      final called = n.finished;
      body = Row(children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(color: (called ? c.secondaryLabel : _green).withOpacity(0.15), shape: BoxShape.circle),
          child: Icon(CupertinoIcons.phone_fill, size: 17, color: called ? c.secondaryLabel : _green),
        ),
        const SizedBox(width: Space.s + 2),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text('Call from ${n.title}', style: PxType.body.copyWith(color: c.label, fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(called ? (n.done && n.at > DateTime.now().millisecondsSinceEpoch ? 'Cancelled' : 'Called ${scheduleLabel(context, n.when!)}') : _cap(scheduleLabel(context, n.when!)),
                style: PxType.caption.copyWith(color: c.secondaryLabel, fontWeight: FontWeight.w600)),
          ]),
        ),
      ]);
    } else if (n.isReminder) {
      body = Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        GestureDetector(
          key: ValueKey('note-done-${message.messageId}'),
          onTap: _toggleDone,
          behavior: HitTestBehavior.opaque,
          child: Padding(padding: const EdgeInsets.only(right: Space.s + 2, top: 1), child: _Tick(done: n.done, color: tint)),
        ),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(n.title,
                style: PxType.body.copyWith(
                  color: n.done ? c.secondaryLabel : c.label,
                  decoration: n.done ? TextDecoration.lineThrough : null,
                )),
            if (n.when != null) ...[const SizedBox(height: 3), when()],
          ]),
        ),
      ]);
    } else {
      body = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Icon(CupertinoIcons.checkmark_square_fill, size: 18, color: tint),
          const SizedBox(width: Space.s),
          Expanded(child: Text(n.title.isEmpty ? 'Checklist' : n.title, style: PxType.headline.copyWith(color: c.label))),
          if (n.items.isNotEmpty)
            Text('${n.ticked} of ${n.items.length}', style: PxType.caption.copyWith(color: n.finished ? tint : c.secondaryLabel, fontWeight: FontWeight.w600)),
        ]),
        if (n.when != null) ...[const SizedBox(height: 3), when()],
        const SizedBox(height: Space.s),
        for (var i = 0; i < n.items.length; i++)
          GestureDetector(
            key: ValueKey('note-item-${message.messageId}-$i'),
            behavior: HitTestBehavior.opaque,
            onTap: () => _toggleItem(i),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _Tick(done: n.items[i].done, color: tint, size: 20),
                const SizedBox(width: Space.s + 2),
                Expanded(
                  child: Text(n.items[i].text,
                      style: PxType.body.copyWith(
                        color: n.items[i].done ? c.secondaryLabel : c.label,
                        decoration: n.items[i].done ? TextDecoration.lineThrough : null,
                      )),
                ),
              ]),
            ),
          ),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => openChecklist(context, messageId: message.messageId, edit: n),
          child: Padding(
            padding: const EdgeInsets.only(top: Space.xs),
            child: Row(children: [
              Icon(CupertinoIcons.add, size: 16, color: c.accent),
              const SizedBox(width: Space.s),
              Text('Add item', style: PxType.subhead.copyWith(color: c.accent, fontWeight: FontWeight.w600)),
            ]),
          ),
        ),
      ]);
    }

    return Align(
      alignment: Alignment.centerRight,
      child: GestureDetector(
        onLongPress: onLongPress == null
            ? null
            : () {
                Haptics.lift();
                onLongPress!(key);
              },
        child: RepaintBoundary(
          key: key,
          child: Container(
            constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.8, minWidth: 200),
            margin: const EdgeInsets.symmetric(vertical: Space.xs, horizontal: Space.xs),
            padding: const EdgeInsets.fromLTRB(Space.m, Space.m - 2, Space.m, Space.m - 2),
            decoration: BoxDecoration(
              color: c.isDark ? const Color(0xFF1C1C1E) : Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: tint.withOpacity(0.45), width: 1),
            ),
            child: body,
          ),
        ),
      ),
    );
  }
}

// ── All of them ───────────────────────────────────────────────────────────────

/// Every reminder and checklist in one list: what's coming up first.
class RemindersPage extends StatefulWidget {
  final void Function(String messageId)? onOpen;
  const RemindersPage({super.key, this.onOpen});

  @override
  State<RemindersPage> createState() => _RemindersPageState();
}

class _RemindersPageState extends State<RemindersPage> {
  late final Stream<List<Message>> _rows = database.messagesDao.watchRecent(Notes.me, 100000);

  @override
  Widget build(BuildContext context) {
    final c = context.px;
    return StreamBuilder<List<Message>>(
      stream: _rows,
      builder: (context, snap) {
        final notes = [
          for (final m in snap.data ?? const <Message>[])
            if (Note.parse(m.plaintext) case final n?) (m, n),
        ];
        final upcoming = notes.where((e) => (e.$2.isReminder && !e.$2.done) || (e.$2.isCall && !e.$2.finished)).toList()
          ..sort((a, b) => a.$2.at.compareTo(b.$2.at));
        final lists = notes.where((e) => e.$2.isChecklist).toList();
        final done = notes.where((e) => e.$2.isReminder && e.$2.done).toList();
        Widget row((Message, Note) e) {
          final (m, n) = e;
          final overdue = n.pending && n.at < DateTime.now().millisecondsSinceEpoch;
          return PxRow(
            leading: PxRowIcon(n.isChecklist ? CupertinoIcons.checkmark_square_fill : (n.isCall ? CupertinoIcons.phone_fill : CupertinoIcons.bell_fill), n.isChecklist ? _teal : (n.isCall ? _green : _orange)),
            title: n.isCall ? 'Call from ${n.title}' : (n.title.isEmpty ? 'Checklist' : n.title),
            subtitle: n.isChecklist
                ? '${n.ticked} of ${n.items.length} done${n.when != null ? ' · ${scheduleLabel(context, n.when!)}' : ''}'
                : (n.when == null ? null : (overdue ? 'Was due ${scheduleLabel(context, n.when!)}' : _cap(scheduleLabel(context, n.when!)))),
            chevron: true,
            onTap: () => _options(m, n),
          );
        }

        return PxListPage(
          title: 'Reminders',
          actions: [
            PxIconButton(CupertinoIcons.add, size: 24, tooltip: 'New', onPressed: () => _new(context)),
          ],
          children: [
            if (notes.isEmpty && snap.hasData)
              Padding(
                padding: const EdgeInsets.all(Space.xxl),
                child: Column(children: [
                  Icon(CupertinoIcons.bell, size: 44, color: c.tertiaryLabel),
                  const SizedBox(height: Space.m),
                  Text('No reminders', style: PxType.headline.copyWith(color: c.label)),
                ]),
              ),
            if (upcoming.isNotEmpty) PxSection(header: 'Reminders', children: [for (final e in upcoming) row(e)]),
            if (lists.isNotEmpty) PxSection(header: 'Checklists', children: [for (final e in lists) row(e)]),
            if (done.isNotEmpty) PxSection(header: 'Done', children: [for (final e in done.take(30)) row(e)]),
          ],
        );
      },
    );
  }

  void _new(BuildContext context) {
    showActions(context, actions: [
      PxAction('Reminder', () => showReminderSheet(context), icon: CupertinoIcons.bell),
      PxAction('Checklist', () => openChecklist(context), icon: CupertinoIcons.checkmark_square),
    ]);
  }

  void _options(Message m, Note n) {
    showActions(context, title: n.title.isEmpty ? null : n.title, actions: [
      if (widget.onOpen != null) PxAction('Show in chat', () => widget.onOpen!(m.messageId), icon: CupertinoIcons.chat_bubble),
      ...noteActions(context, m, n),
    ]);
  }
}

/// What can be done to a reminder or checklist: in the chat's long-press menu
/// and in the list.
List<PxAction> noteActions(BuildContext context, Message m, Note n) => [
      if (n.isCall && !n.finished)
        PxAction('Cancel call', () async {
          final err = await FakeCalls.cancel(m.messageId);
          if (err != null && context.mounted) showToast(context, err);
        }, icon: CupertinoIcons.phone_down, destructive: true),
      if (n.isReminder)
        PxAction(n.done ? 'Not done' : 'Mark done', () => Notes.save(m.messageId, n.copy(done: !n.done)), icon: CupertinoIcons.checkmark_circle),
      if (n.isReminder)
        PxAction('Edit', () => showReminderSheet(context, messageId: m.messageId, edit: n), icon: CupertinoIcons.pencil),
      if (n.isChecklist)
        PxAction('Edit', () => openChecklist(context, messageId: m.messageId, edit: n), icon: CupertinoIcons.pencil),
      PxAction('Delete', () async {
        final ok = await showConfirm(context, title: n.isChecklist ? 'Delete this checklist?' : (n.isCall ? 'Delete this call?' : 'Delete this reminder?'), confirm: 'Delete', destructive: true);
        if (!ok) return;
        if (n.isCall && !n.finished) await FakeCalls.cancel(m.messageId);
        await Notes.forget(m.messageId);
        await database.messagesDao.deleteMessage(m.messageId);
      }, icon: CupertinoIcons.trash, destructive: true),
    ];
