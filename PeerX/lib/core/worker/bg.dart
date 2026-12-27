import 'dart:async';
import 'dart:isolate';

/// Two long-lived background isolates for heavy work (crypto, JSON, files).
///
/// Starting a fresh isolate for every job (Isolate.run) creates and tears
/// down a thread each time, and the Dart VM has crashed on that thread exit
/// in the field. These workers start once and stay.
///
/// Same rules as Isolate.run: only pass top-level or static functions, or
/// closures that capture nothing but plain data.
Future<R> bg<R>(FutureOr<R> Function() job) => _Pool.instance.run(job);

class _Worker {
  _Worker(this.send, this.isolate);
  final SendPort send;
  final Isolate isolate;
  int busy = 0;
}

class _Pool {
  _Pool._();
  static final instance = _Pool._();
  static const _size = 2;

  final _workers = <_Worker>[];
  Future<void>? _starting;

  Future<void> _start() async {
    for (var i = _workers.length; i < _size; i++) {
      final ready = ReceivePort();
      final iso = await Isolate.spawn(_main, ready.sendPort, debugName: 'peerx-bg-$i');
      final port = await ready.first as SendPort;
      _workers.add(_Worker(port, iso));
    }
  }

  Future<R> run<R>(FutureOr<R> Function() job) async {
    if (_workers.length < _size) {
      await (_starting ??= _start().whenComplete(() => _starting = null));
    }
    if (_workers.isEmpty) return Isolate.run(job);
    final w = _workers.reduce((a, b) => a.busy <= b.busy ? a : b);
    final reply = ReceivePort();
    w.busy++;
    try {
      w.send.send([job, reply.sendPort]);
      final msg = await reply.first as List;
      if (msg[0] == 'ok') return msg[1] as R;
      final err = msg[1];
      final st = msg[2] is String ? StackTrace.fromString(msg[2] as String) : StackTrace.current;
      Error.throwWithStackTrace(err is String ? RemoteError(err, msg[2] as String? ?? '') : err as Object, st);
    } catch (e) {
      // A job that can't be sent (captures something unsendable) still runs.
      if (e is ArgumentError && e.toString().contains('Illegal argument in isolate message')) {
        return Isolate.run(job);
      }
      rethrow;
    } finally {
      w.busy--;
      reply.close();
    }
  }

  static void _main(SendPort ready) {
    final inbox = ReceivePort();
    ready.send(inbox.sendPort);
    inbox.listen((m) async {
      final list = m as List;
      final job = list[0] as FutureOr<Object?> Function();
      final out = list[1] as SendPort;
      try {
        final r = await job();
        out.send(['ok', r]);
      } catch (e, st) {
        try {
          out.send(['err', e, st.toString()]);
        } catch (_) {
          out.send(['err', e.toString(), st.toString()]);
        }
      }
    });
  }
}
