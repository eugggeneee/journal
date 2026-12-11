import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:file_picker/file_picker.dart';
import 'package:share_plus/share_plus.dart';

enum PickTextStatus { selected, cancelled, tooLarge, unreadable }

typedef PickedText = ({PickTextStatus status, String? text});

/// Файловый обмен для резервной копии. Весь код плагинов собран здесь: остальное приложение их не знает.
class FileIo {
  const FileIo._();

  /// Отдаёт текст как файл [name] через системное меню «Поделиться» (там можно сохранить в «Файлы», на диск
  /// или отправить себе). Возвращает false, если системное меню не открылось.
  static Future<bool> shareText(
    String name,
    String content, {
    required Rect origin,
    String mimeType = 'application/json',
  }) async {
    try {
      final bytes = Uint8List.fromList(utf8.encode(content));
      final file = XFile.fromData(bytes, mimeType: mimeType, name: name);
      await SharePlus.instance.share(
        ShareParams(
          files: [file],
          fileNameOverrides: [name],
          sharePositionOrigin: origin,
        ),
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Ограничивает Dart-буфер до декодирования; метаданные не считаются
  /// надёжными, поэтому фактически прочитанный размер тоже проверяется.
  static Future<PickedText> pickText({required int maxBytes}) async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.any,
        withData: false,
        withReadStream: true,
      );
      if (result == null || result.files.isEmpty) {
        return (status: PickTextStatus.cancelled, text: null);
      }

      final file = result.files.first;
      if (file.size > maxBytes) {
        return (status: PickTextStatus.tooLarge, text: null);
      }
      final stream = file.readStream;
      if (stream == null) {
        // Не перечитываем целиком через bytes или путь файла.
        return (status: PickTextStatus.unreadable, text: null);
      }
      final buffer = BytesBuilder();
      await for (final chunk in stream) {
        if (chunk.length > maxBytes - buffer.length) {
          return (status: PickTextStatus.tooLarge, text: null);
        }
        buffer.add(chunk);
      }
      return (
        status: PickTextStatus.selected,
        text: utf8.decode(buffer.takeBytes(), allowMalformed: false),
      );
    } catch (_) {
      return (status: PickTextStatus.unreadable, text: null);
    }
  }
}
