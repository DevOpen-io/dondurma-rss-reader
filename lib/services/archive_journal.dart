import 'dart:convert';
import 'dart:typed_data';

/// Pure format of the journaled article archive (ADR-002): a snapshot JSON
/// document plus an append-only log of framed deltas. No I/O here, so the
/// same code runs on the UI isolate, in a helper isolate and on the web.
///
/// Frame: 4-byte big-endian payload length, 4-byte big-endian FNV-1a-32 of
/// the payload, then the UTF-8 JSON payload. The first frame of a log is its
/// header `{"gen": G}`; the log only applies to the snapshot of the same
/// generation. A delta is `{"r": {key: record|null}, "p": {key: fields},
/// "s": {key: iso|null}, "e": epoch}` with every part optional; `p` patches
/// the named fields of an existing record (an unchanged body is not
/// rewritten). One frame is one atomic mutation.

const int journalFrameOverhead = 8;

/// Bytes enough to hold any header frame (`{"gen":<int64>}` + overhead).
const int journalHeadBytes = 64;

int _fnv1a32(Uint8List bytes, int start, int end) {
  var hash = 0x811c9dc5;
  for (var i = start; i < end; i++) {
    hash ^= bytes[i];
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return hash;
}

Uint8List encodeJournalFrame(Object payload) {
  final body = utf8.encode(jsonEncode(payload));
  final frame = Uint8List(journalFrameOverhead + body.length);
  final view = ByteData.sublistView(frame);
  view.setUint32(0, body.length);
  frame.setRange(journalFrameOverhead, frame.length, body);
  view.setUint32(4, _fnv1a32(frame, journalFrameOverhead, frame.length));
  return frame;
}

Uint8List journalHeader(int generation) =>
    encodeJournalFrame({'gen': generation});

/// How a run of frames ended: [clean] at the end of the bytes; [torn] in a
/// final frame that was never completely written — fewer bytes than its
/// header, or bytes that never reached the disk (all zero) — an interrupted
/// append the next writer cuts; [corrupt] in anything else that fails to
/// verify. A complete final frame whose checksum fails is [corrupt], not
/// torn: a checksum failure is no proof the frame was never committed (an
/// acknowledged frame can go bad), so it fails closed and is kept.
enum JournalTail { clean, torn, corrupt }

bool _allZero(Uint8List bytes, int start, int end) {
  for (var i = start; i < end; i++) {
    if (bytes[i] != 0) return false;
  }
  return true;
}

/// Decodes the frames of [bytes] from [start]; [onFrame] gets each verified
/// payload in order. [end] is the offset just after the last good frame.
({int end, JournalTail tail}) readJournalFrames(
  Uint8List bytes,
  int start,
  void Function(Object? payload) onFrame,
) {
  final view = ByteData.sublistView(bytes);
  var at = start;
  while (at < bytes.length) {
    // The file grew but nothing of the append reached the disk.
    if (_allZero(bytes, at, bytes.length)) {
      return (end: at, tail: JournalTail.torn);
    }
    if (bytes.length - at < journalFrameOverhead) {
      return (end: at, tail: JournalTail.torn);
    }
    final length = view.getUint32(at);
    final next = at + journalFrameOverhead + length;
    if (next > bytes.length) return (end: at, tail: JournalTail.torn);
    final payloadStart = at + journalFrameOverhead;
    Object? payload;
    var valid = _fnv1a32(bytes, payloadStart, next) == view.getUint32(at + 4);
    if (valid) {
      try {
        payload = jsonDecode(
          utf8.decode(Uint8List.sublistView(bytes, payloadStart, next)),
        );
      } catch (_) {
        valid = false;
      }
    }
    if (!valid) {
      // Only a final frame whose payload never reached the disk is torn.
      final unwritten =
          next == bytes.length &&
          _allZero(bytes, at + journalFrameOverhead, next);
      return (
        end: at,
        tail: unwritten ? JournalTail.torn : JournalTail.corrupt,
      );
    }
    onFrame(payload);
    at = next;
  }
  return (end: at, tail: JournalTail.clean);
}

/// Generation named by the header frame at the start of [bytes]; null when
/// the header is missing, incomplete, invalid or of an unsupported format
/// (any member besides `gen`). A non-empty log without a header is never
/// treated as absent: callers fail closed ([loadJournalState]).
({int generation, int length})? readJournalHeader(Uint8List bytes) {
  if (bytes.length < journalFrameOverhead) return null;
  final view = ByteData.sublistView(bytes);
  final length = journalFrameOverhead + view.getUint32(0);
  if (length > bytes.length) return null;
  if (_fnv1a32(bytes, journalFrameOverhead, length) != view.getUint32(4)) {
    return null;
  }
  try {
    final payload = jsonDecode(
      utf8.decode(Uint8List.sublistView(bytes, journalFrameOverhead, length)),
    );
    if (payload is Map && payload.length == 1 && payload['gen'] is int) {
      return (generation: payload['gen'] as int, length: length);
    }
  } catch (_) {}
  return null;
}

/// Decodes archive state of [schema]. Null when undecodable or foreign —
/// callers must refuse to overwrite it. A container of the wrong type also
/// fails closed (#40).
Map<String, dynamic>? decodeArchiveState(String? raw, {required int schema}) {
  if (raw == null || raw.isEmpty) return null;
  try {
    return decodeArchiveObject(jsonDecode(raw), schema: schema);
  } catch (_) {
    return null;
  }
}

Map<String, dynamic>? decodeArchiveObject(
  Object? decoded, {
  required int schema,
}) {
  if (decoded is! Map || decoded['schema'] != schema) return null;
  for (final key in const ['records', 'seen', 'quarantine']) {
    if (decoded.containsKey(key) && decoded[key] is! Map) return null;
  }
  Map<String, dynamic> map(String key) => decoded[key] is Map
      ? Map<String, dynamic>.from(decoded[key] as Map)
      : <String, dynamic>{};
  return {
    'schema': schema,
    'records': map('records'),
    'seen': map('seen'),
    'quarantine': map('quarantine'),
    'epoch': decoded['epoch'] is int ? decoded['epoch'] as int : 0,
  };
}

int archiveGeneration(Object? decoded) =>
    decoded is Map && decoded['gen'] is int ? decoded['gen'] as int : 0;

/// Applies one delta payload to [state] in place. Throws [FormatException]
/// for a payload that is not a delta.
void applyJournalDelta(Map<String, dynamic> state, Object? delta) {
  if (delta is! Map) throw const FormatException('journal delta');
  // 'q' (folded deltas only, never on disk): records a patch in the folded
  // run needed — checked before anything changes, so a fold that must
  // fail changes nothing.
  final required = delta['q'];
  if (required != null) {
    final records = state['records'] as Map<String, dynamic>;
    if (required is! List || required.any((key) => records[key] is! Map)) {
      throw const FormatException('journal patch');
    }
  }
  void merge(String part, String key) {
    final changes = delta[part];
    if (changes == null) return;
    if (changes is! Map) throw const FormatException('journal delta part');
    final target = state[key] as Map<String, dynamic>;
    for (final MapEntry(:key, :value) in changes.entries) {
      if (value == null) {
        target.remove(key);
      } else {
        target[key as String] = value;
      }
    }
  }

  merge('r', 'records');
  merge('s', 'seen');
  final patches = delta['p'];
  if (patches != null) {
    if (patches is! Map) throw const FormatException('journal patch part');
    final records = state['records'] as Map<String, dynamic>;
    for (final MapEntry(:key, :value) in patches.entries) {
      final base = records[key];
      if (base is! Map || value is! Map) {
        throw const FormatException('journal patch');
      }
      records[key as String] = <String, dynamic>{
        ...Map<String, dynamic>.from(base),
        ...Map<String, dynamic>.from(value),
      };
    }
  }
  final epoch = delta['e'];
  if (epoch != null) {
    if (epoch is! int) throw const FormatException('journal epoch');
    state['epoch'] = epoch;
  }
}

/// The frames of [bytes] folded into ONE delta with the same effect as
/// applying them in order ([applyJournalDelta]): per key the last replace
/// or delete wins and later patches merge into it, patches on a key with
/// no replace in the run merge with each other, the last stamp and epoch
/// win. Its size is bounded by the keys touched, not by the frame count —
/// so a long unseen suffix is decoded and folded off the UI isolate and
/// applied there in one bounded, atomic step. Patches that precede every
/// replace of their key in the run name it in `q`: the record must exist
/// where the fold is applied, as in-order replay requires. Pure: callable
/// in any isolate. [tail] is [JournalTail.corrupt] for a frame that is not a
/// delta, or a patch on a key this run deleted.
({Map<String, Object?>? delta, int end, JournalTail tail, int frames})
foldJournalFrames(Uint8List bytes) {
  final records = <String, Object?>{};
  final patches = <String, Map<String, dynamic>>{};
  // Keys patched before any replace in the run: their record must exist
  // in the state the fold is applied to, as in-order replay requires.
  final required = <String>{};
  final seen = <String, Object?>{};
  Object? epoch;
  var frames = 0;
  void fold(Object? delta) {
    if (delta is! Map) throw const FormatException('journal delta');
    Map<dynamic, dynamic>? part(String name) {
      final value = delta[name];
      if (value == null) return null;
      if (value is! Map) throw const FormatException('journal delta part');
      return value;
    }

    for (final MapEntry(:key, :value) in (part('r') ?? const {}).entries) {
      records[key as String] = value;
      patches.remove(key);
    }
    for (final MapEntry(:key, :value) in (part('s') ?? const {}).entries) {
      seen[key as String] = value;
    }
    for (final MapEntry(:key, :value) in (part('p') ?? const {}).entries) {
      if (value is! Map) throw const FormatException('journal patch');
      final name = key as String;
      if (records.containsKey(name)) {
        final base = records[name];
        if (base is! Map) throw const FormatException('journal patch');
        records[name] = <String, dynamic>{
          ...Map<String, dynamic>.from(base),
          ...Map<String, dynamic>.from(value),
        };
      } else {
        required.add(name);
        patches[name] = <String, dynamic>{
          ...?patches[name],
          ...Map<String, dynamic>.from(value),
        };
      }
    }
    final e = delta['e'];
    if (e != null) {
      if (e is! int) throw const FormatException('journal epoch');
      epoch = e;
    }
    frames++;
  }

  final ({int end, JournalTail tail}) read;
  try {
    read = readJournalFrames(bytes, 0, fold);
  } on FormatException {
    return (delta: null, end: 0, tail: JournalTail.corrupt, frames: 0);
  }
  return (
    delta: frames == 0
        ? null
        : {
            if (required.isNotEmpty) 'q': required.toList(),
            if (records.isNotEmpty) 'r': records,
            if (seen.isNotEmpty) 's': seen,
            if (patches.isNotEmpty) 'p': patches,
            'e': ?epoch,
          },
    end: read.end,
    tail: read.tail,
    frames: frames,
  );
}

/// A full load of snapshot + log. [state] is null when the snapshot or a
/// non-final log frame is undecodable (fail closed). [offset] is where the
/// next delta frame goes (0 when the log must be recreated: missing, stale
/// or headerless). [validLength] is the end of the last good frame.
class JournalLoad {
  const JournalLoad({
    required this.state,
    required this.snapshotMissing,
    required this.generation,
    required this.snapshotBytes,
    required this.logGeneration,
    required this.offset,
    required this.logLength,
    required this.tail,
  });

  final Map<String, dynamic>? state;
  final bool snapshotMissing;
  final int generation;
  final int snapshotBytes;

  /// Header generation of the log; null when there is no usable log.
  final int? logGeneration;
  final int offset;
  final int logLength;
  final JournalTail tail;

  /// The log belongs to this snapshot and its frames were replayed.
  bool get logApplies => logGeneration == generation && offset > 0;
}

/// Replays [log] onto [snapshot]. Pure: callable in any isolate.
JournalLoad loadJournalState(
  String? snapshot,
  Uint8List? log, {
  required int schema,
}) {
  final header = log == null ? null : readJournalHeader(log);
  if (snapshot == null || snapshot.isEmpty) {
    return JournalLoad(
      state: null,
      snapshotMissing: true,
      generation: 0,
      snapshotBytes: 0,
      logGeneration: header?.generation,
      offset: 0,
      logLength: log?.length ?? 0,
      tail: JournalTail.clean,
    );
  }
  Object? decoded;
  try {
    decoded = jsonDecode(snapshot);
  } catch (_) {}
  final state = decodeArchiveObject(decoded, schema: schema);
  final generation = archiveGeneration(decoded);
  JournalLoad result(
    Map<String, dynamic>? state, {
    int offset = 0,
    JournalTail tail = JournalTail.clean,
  }) => JournalLoad(
    state: state,
    snapshotMissing: false,
    generation: generation,
    snapshotBytes: snapshot.length,
    logGeneration: header?.generation,
    offset: offset,
    logLength: log?.length ?? 0,
    tail: tail,
  );
  if (log != null && log.isNotEmpty && header == null) {
    // Damaged or of a format this build cannot read: it may hold
    // acknowledged frames. Never treated as an absent log.
    return result(null, tail: JournalTail.corrupt);
  }
  if (state == null || log == null || header == null) return result(state);
  // A log one generation behind is stale: a compaction (or reset) published
  // this snapshot, which holds its frames, and died before the fresh log.
  // A newer log means the caller raced a compaction; the caller decides.
  // Any other gap was never produced by this protocol: fail closed.
  if (header.generation == generation - 1 || header.generation > generation) {
    return result(state);
  }
  if (header.generation != generation) {
    return result(null, tail: JournalTail.corrupt);
  }
  try {
    final read = readJournalFrames(
      log,
      header.length,
      (payload) => applyJournalDelta(state, payload),
    );
    if (read.tail == JournalTail.corrupt) {
      return result(null, offset: read.end, tail: read.tail);
    }
    return result(state, offset: read.end, tail: read.tail);
  } on FormatException {
    return result(null, offset: header.length, tail: JournalTail.corrupt);
  }
}

/// Snapshot text of [state] at [generation]. The generation is the first
/// member so a writer can check it from the first bytes alone
/// ([snapshotGenerationOf]).
String encodeArchiveSnapshot(Map<String, dynamic> state, int generation) =>
    jsonEncode({'gen': generation, ...state});

final _snapshotPrefix = RegExp(r'^\{"gen":(\d{1,18})[,}]');

/// Generation named by the first bytes of a snapshot; null when they name
/// none.
int? snapshotGenerationOf(String head) {
  final match = _snapshotPrefix.firstMatch(head);
  return match == null ? null : int.parse(match.group(1)!);
}

/// The delta part for records changed from [records] to [changes]: a patch
/// of the differing fields when the stored record is a map holding every
/// key of the new one, else the whole record (or null: deleted). Unchanged
/// records are left out.
({Map<String, Object?> replace, Map<String, Object?> patch}) recordDelta(
  Map<String, dynamic> records,
  Map<String, Object?> changes,
) {
  final replace = <String, Object?>{};
  final patch = <String, Object?>{};
  for (final MapEntry(:key, :value) in changes.entries) {
    final base = records[key];
    if (value is! Map || base is! Map) {
      replace[key] = value;
      continue;
    }
    if (base.keys.any((k) => !value.containsKey(k))) {
      replace[key] = value;
      continue;
    }
    final fields = <String, Object?>{
      for (final MapEntry(key: field, value: v) in value.entries)
        if (!base.containsKey(field) || !jsonValueEquals(base[field], v))
          field as String: v,
    };
    if (fields.isNotEmpty) patch[key] = fields;
  }
  return (replace: replace, patch: patch);
}

/// Deep equality of decoded JSON values.
bool jsonValueEquals(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final MapEntry(:key, :value) in a.entries) {
      if (!b.containsKey(key) || !jsonValueEquals(value, b[key])) return false;
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!jsonValueEquals(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}
