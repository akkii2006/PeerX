import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import '../messages/group_protocol.dart';
import '../../data/db/database.dart';
import '../settings/settings_service.dart';

// Large attachments don't travel as one huge message. They are cut into small
// pieces, each encrypted and sent as an ordinary message, so that:
//   - the sender can show real progress (a piece is acknowledged one by one),
//   - the receiver can show real progress as pieces arrive,
//   - a dropped connection loses one piece, not the whole file,
//   - the relay only ever sees small, uniform messages.

/// Bytes of the file in each piece (before encryption).
const chunkRawBytes = 256 * 1024;

/// A 500 MB attachment is about 2000 pieces; anything claiming more is refused.
const maxChunks = 2100;

const _magic = [0x00, 0x50, 0x58, 0x4B]; // NUL P X K: never starts a text message

class ChunkFrame {
  final String    transferId;
  final int       index;
  final int       total;
  final String    kind; // image | audio | file, for the "receiving" placeholder
  final String    name;
  final Uint8List data;
  final String?   groupId; // set when the file was sent to a group
  const ChunkFrame({
    required this.transferId,
    required this.index,
    required this.total,
    required this.kind,
    required this.name,
    required this.data,
    this.groupId,
  });
}

/// Letters, digits, dash and underscore: nothing that could change a path.
final _idPattern = RegExp(r'^[A-Za-z0-9_\-]{8,64}$');

/// Splits [framed] (an attachment frame) into pieces ready to encrypt. Each
/// piece is made only when it is read, so a big file is never held twice.
List<Uint8List> splitIntoChunkFrames({
  required String    transferId,
  required Uint8List framed,
  required String    kind,
  required String    name,
  String?            groupId,
}) {
  final total = (framed.length / chunkRawBytes).ceil().clamp(1, 1 << 30);
  if (total > maxChunks) throw ArgumentError('attachment too large');
  return _Frames(total, (i) {
    final start = i * chunkRawBytes;
    final end   = (start + chunkRawBytes > framed.length) ? framed.length : start + chunkRawBytes;
    final header = utf8.encode(jsonEncode({
      't': transferId, 'i': i, 'n': total, 'k': kind, 'nm': name,
      if (groupId != null) 'gr': groupId,
    }));
    final out = BytesBuilder(copy: false)
      ..add(_magic)
      ..add(Uint8List(4)..buffer.asByteData().setUint32(0, header.length))
      ..add(header)
      ..add(Uint8List.sublistView(framed, start, end));
    return out.takeBytes();
  });
}

class _Frames extends ListBase<Uint8List> {
  _Frames(this.length, this._make);
  @override
  final int length;
  final Uint8List Function(int) _make;
  @override
  set length(int _) => throw UnsupportedError('fixed');
  @override
  Uint8List operator [](int i) {
    RangeError.checkValidIndex(i, this);
    return _make(i);
  }
  @override
  void operator []=(int i, Uint8List v) => throw UnsupportedError('read only');
}

ChunkFrame? parseChunkFrame(Uint8List bytes) {
  if (bytes.length < 8) return null;
  for (var i = 0; i < 4; i++) {
    if (bytes[i] != _magic[i]) return null;
  }
  try {
    final headerLen = ByteData.sublistView(bytes, 4, 8).getUint32(0);
    if (headerLen > 2048 || 8 + headerLen > bytes.length) return null;
    final h = jsonDecode(utf8.decode(bytes.sublist(8, 8 + headerLen))) as Map<String, dynamic>;

    final id    = h['t'] as String?;
    final index = (h['i'] as num).toInt();
    final total = (h['n'] as num).toInt();
    if (id == null || !_idPattern.hasMatch(id)) return null; // ends up in a path
    if (total < 1 || total > maxChunks || index < 0 || index >= total) return null;

    final data = Uint8List.sublistView(bytes, 8 + headerLen);
    if (data.length > chunkRawBytes) return null;

    final kind = (h['k'] == 'image' || h['k'] == 'audio') ? h['k'] as String : 'file';
    final gr = h['gr'];
    if (gr != null && (gr is! String || !isValidGroupId(gr))) return null;
    var name = (h['nm'] as String?) ?? 'file';
    if (name.length > 120) name = name.substring(0, 120);
    return ChunkFrame(
      transferId: id, index: index, total: total, kind: kind, name: name, data: data,
      groupId: gr as String?,
    );
  } catch (_) {
    return null;
  }
}

// ── Receiving: pieces are kept on disk until the file is complete ────────────

Future<Directory> transferDir(String transferId) async {
  final base = await getApplicationSupportDirectory();
  final d = Directory('${base.path}/transfers/$transferId');
  if (!await d.exists()) await d.create(recursive: true);
  return d;
}

Future<void> saveChunk(Directory dir, ChunkFrame c) async {
  final f = File('${dir.path}/${c.index}');
  // Pieces can arrive twice (the relay re-sends anything unconfirmed); the
  // second copy is identical, so there is nothing to do.
  if (!await f.exists()) await f.writeAsBytes(c.data, flush: true);
}

Future<int> countChunks(Directory dir) async {
  var n = 0;
  await for (final e in dir.list()) {
    if (e is File && RegExp(r'^\d+$').hasMatch(e.uri.pathSegments.last)) n++;
  }
  return n;
}

/// Joins pieces 0..total-1 back into the attachment frame.
Future<Uint8List> assembleChunks(Directory dir, int total) async {
  final out = BytesBuilder(copy: false);
  for (var i = 0; i < total; i++) {
    out.add(await File('${dir.path}/$i').readAsBytes());
  }
  return out.takeBytes();
}

/// Removes half-received transfers that never finished.
Future<void> cleanupOldTransfers({Duration olderThan = const Duration(days: 2)}) async {
  try {
    final base = await getApplicationSupportDirectory();
    final root = Directory('${base.path}/transfers');
    if (!await root.exists()) return;
    final cutoff = DateTime.now().subtract(olderThan);
    await for (final e in root.list()) {
      if (e is Directory && (await e.stat()).modified.isBefore(cutoff)) {
        await e.delete(recursive: true);
      }
    }
  } catch (_) {}
}

/// Live progress (0..1) of files currently being received, by transfer ID.
/// The chat bubble listens to this.
class TransferProgress {
  TransferProgress._();
  static final _byId = <String, ValueNotifier<double>>{};

  static ValueNotifier<double> of(String transferId) =>
      _byId.putIfAbsent(transferId, () => ValueNotifier<double>(0));

  static void finish(String transferId) {
    // Not disposed: a bubble may still be listening for a moment.
    _byId.remove(transferId)?.value = 1;
  }
}

/// A "receiving" placeholder whose pieces are gone (the sender gave up and the
/// leftovers were cleaned up) would show progress forever. Mark it failed.
Future<void> failOrphanedTransfers() async {
  try {
    final base = await getApplicationSupportDirectory();
    final settings = SettingsService();
    for (final id in settings.pendingTransfers()) {
      final dir = Directory('${base.path}/transfers/$id');
      if (!await dir.exists()) {
        await database.messagesDao.savePlaintext(id, '[file not received]');
        await settings.removePendingTransfer(id);
      }
    }
  } catch (_) {}
}
