import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Streams an archive snapshot (`{"gen":…,"schema":…,"records":{…},
/// "seen":{…},"quarantine":{…},"epoch":…}` — schema 2, with or without the
/// journal's leading `gen`) without decoding it whole: each entry of the
/// top-level maps is handed over as its raw JSON text, and only that one
/// value is decoded by the caller. Memory stays bounded by the largest
/// single entry plus one read chunk (Phase 4 G: bounded-memory migration).
///
/// Pure byte scanning: strings (with escapes) are skipped as opaque, so
/// braces inside text never count. Throws [FormatException] for anything
/// that is not such an object.
class ArchiveSnapshotScanner {
  ArchiveSnapshotScanner(this.file, {this.chunkSize = 1 << 20});

  final File file;
  final int chunkSize;

  /// Top-level scalar members (`gen`, `schema`, `epoch`) as decoded values.
  final scalars = <String, Object?>{};

  /// Calls [onEntry] with (map name, entry key, raw JSON value) for every
  /// entry of every top-level map, in file order.
  void scan(void Function(String map, String key, String rawValue) onEntry) {
    final raf = file.openSync();
    try {
      _Reader(raf, chunkSize).parseTop(scalars, onEntry);
    } finally {
      raf.closeSync();
    }
  }
}

const _quote = 0x22, _backslash = 0x5c;

class _Reader {
  _Reader(this._raf, this._chunkSize);

  final RandomAccessFile _raf;
  final int _chunkSize;
  Uint8List _buf = Uint8List(0);
  int _pos = 0;
  bool _eof = false;

  /// While capturing: bytes of earlier buffers, and where the capture
  /// starts in the current one. Whole slices are copied, never byte by
  /// byte.
  BytesBuilder? _captured;
  int _captureStart = 0;

  bool _more() {
    if (_pos < _buf.length) return true;
    if (_eof) return false;
    final captured = _captured;
    if (captured != null && _captureStart < _buf.length) {
      captured.add(Uint8List.sublistView(_buf, _captureStart));
    }
    final chunk = _raf.readSync(_chunkSize);
    _pos = 0;
    _captureStart = 0;
    if (chunk.isEmpty) {
      _eof = true;
      _buf = Uint8List(0);
      return false;
    }
    _buf = chunk;
    return true;
  }

  int _peek() {
    if (!_more()) throw const FormatException('unexpected end');
    return _buf[_pos];
  }

  int _next() {
    final c = _peek();
    _pos++;
    return c;
  }

  void _ws() {
    while (_more()) {
      final c = _buf[_pos];
      if (c == 0x20 || c == 0x0a || c == 0x0d || c == 0x09) {
        _pos++;
      } else {
        return;
      }
    }
  }

  void _expect(int c) {
    _ws();
    if (_next() != c) {
      throw FormatException('expected ${String.fromCharCode(c)}');
    }
  }

  /// After an opening quote: up to and including the closing one.
  void _skipStringBody() {
    while (true) {
      if (!_more()) throw const FormatException('unterminated string');
      final buf = _buf;
      var i = _pos;
      final end = buf.length;
      while (i < end) {
        final c = buf[i];
        if (c == _quote) {
          _pos = i + 1;
          return;
        }
        if (c == _backslash) {
          if (i + 1 >= end) {
            // The escaped byte is in the next chunk.
            _pos = end;
            _next();
            break;
          }
          i += 2;
          continue;
        }
        i++;
      }
      if (identical(buf, _buf) && i >= end) _pos = end;
    }
  }

  void _startCapture() {
    _captured = BytesBuilder(copy: true);
    _captureStart = _pos;
  }

  Uint8List _endCapture() {
    final captured = _captured!;
    captured.add(Uint8List.sublistView(_buf, _captureStart, _pos));
    _captured = null;
    return captured.takeBytes();
  }

  /// A JSON string, decoded.
  String _string() {
    _ws();
    _startCapture();
    if (_next() != _quote) {
      _captured = null;
      throw const FormatException('expected a string');
    }
    _skipStringBody();
    return jsonDecode(utf8.decode(_endCapture())) as String;
  }

  /// Skips one JSON value.
  void _skipValue() {
    _ws();
    final c = _peek();
    if (c == _quote) {
      _pos++;
      _skipStringBody();
      return;
    }
    if (c == 0x7b || c == 0x5b) {
      var depth = 0;
      while (true) {
        if (!_more()) throw const FormatException('unexpected end');
        final buf = _buf;
        var i = _pos;
        final end = buf.length;
        var closed = false;
        var crossed = false;
        while (i < end) {
          final d = buf[i];
          if (d == _quote) {
            _pos = i + 1;
            _skipStringBody();
            if (!identical(buf, _buf)) {
              crossed = true; // the string ended in a later chunk
              break;
            }
            i = _pos;
            continue;
          }
          if (d == 0x7b || d == 0x5b) {
            depth++;
          } else if (d == 0x7d || d == 0x5d) {
            depth--;
            if (depth == 0) {
              _pos = i + 1;
              closed = true;
              break;
            }
          }
          i++;
        }
        if (closed) return;
        if (!crossed) _pos = end;
      }
    }
    // A number, true, false or null: up to the next delimiter.
    var any = false;
    while (_more()) {
      final d = _buf[_pos];
      if (d == 0x2c || d == 0x7d || d == 0x5d || d <= 0x20) break;
      _pos++;
      any = true;
    }
    if (!any) throw const FormatException('expected a value');
  }

  String _rawValue() {
    _ws();
    _startCapture();
    try {
      _skipValue();
    } catch (_) {
      _captured = null;
      rethrow;
    }
    return utf8.decode(_endCapture());
  }

  void parseTop(
    Map<String, Object?> scalars,
    void Function(String map, String key, String rawValue) onEntry,
  ) {
    _expect(0x7b);
    _ws();
    if (_peek() == 0x7d) {
      _next();
      return;
    }
    while (true) {
      final name = _string();
      _expect(0x3a);
      _ws();
      if (_peek() == 0x7b) {
        _next();
        _ws();
        if (_peek() == 0x7d) {
          _next();
        } else {
          while (true) {
            final key = _string();
            _expect(0x3a);
            onEntry(name, key, _rawValue());
            _ws();
            final sep = _next();
            if (sep == 0x7d) break;
            if (sep != 0x2c) throw const FormatException('expected , or }');
          }
        }
      } else {
        scalars[name] = jsonDecode(_rawValue());
      }
      _ws();
      final sep = _next();
      if (sep == 0x7d) break;
      if (sep != 0x2c) throw const FormatException('expected , or }');
    }
    _ws();
    if (_pos < _buf.length) throw const FormatException('trailing bytes');
  }
}
