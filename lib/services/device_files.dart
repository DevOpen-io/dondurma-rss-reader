import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';

import '../utils/platform_caps.dart';

/// Why a picked file could not be read (as opposed to a file that was read
/// and turned out not to be what was asked for).
enum DeviceFileProblem { unreadable, tooLarge }

class DeviceFileException implements Exception {
  const DeviceFileException(this.problem);
  final DeviceFileProblem problem;
  @override
  String toString() => 'DeviceFileException(${problem.name})';
}

/// Saves a file where the user chooses in the Android system "save as"
/// dialog (ACTION_CREATE_DOCUMENT, handled in `AppActivity`), and reads a
/// file the user picks.
abstract final class DeviceFiles {
  static const _channel = MethodChannel('io.devopen.dondurma/files');

  /// Asks for a place for [name] and writes [bytes] there. True when
  /// saved, null when the user cancelled, false on an error.
  static Future<bool?> save(
    String name,
    String mimeType,
    Uint8List bytes,
  ) async {
    try {
      return await _channel.invokeMethod<bool>('saveFile', {
        'name': name,
        'mimeType': mimeType,
        'bytes': bytes,
      });
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// The bytes of a file the user picks from [group], or null when they
  /// cancel. Throws [DeviceFileException] when it cannot be read or holds
  /// more than [maxBytes].
  ///
  /// On Android the file is read to its end through the system "open"
  /// dialog (ACTION_OPEN_DOCUMENT, `AppActivity`): the file_selector plugin
  /// sized its read from the provider's reported size, which the Downloads
  /// provider gives as 0 B for a file saved with [save] — a backup the app
  /// saved itself then read as empty (D-2).
  static Future<Uint8List?> pick(
    XTypeGroup group, {
    required int maxBytes,
  }) async {
    if (PlatformCaps.isAndroid) {
      try {
        return await _channel.invokeMethod<Uint8List>('openFile', {
          'mimeTypes': group.mimeTypes ?? const <String>[],
          'maxBytes': maxBytes,
        });
      } on PlatformException catch (e) {
        throw DeviceFileException(
          e.code == 'tooLarge'
              ? DeviceFileProblem.tooLarge
              : DeviceFileProblem.unreadable,
        );
      }
    }
    final file = await openFile(acceptedTypeGroups: [group]);
    if (file == null) return null;
    final Uint8List bytes;
    try {
      // A size the platform reports is checked before reading only to
      // refuse early; the bytes read are checked again below.
      if (await file.length() > maxBytes) {
        throw const DeviceFileException(DeviceFileProblem.tooLarge);
      }
      bytes = await file.readAsBytes();
    } on DeviceFileException {
      rethrow;
    } catch (_) {
      throw const DeviceFileException(DeviceFileProblem.unreadable);
    }
    if (bytes.length > maxBytes) {
      throw const DeviceFileException(DeviceFileProblem.tooLarge);
    }
    return bytes;
  }
}
