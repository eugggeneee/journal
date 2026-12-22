import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:share_plus/share_plus.dart';

enum PickTextStatus { selected, cancelled, wrongType, tooLarge, unreadable }

enum BackupSaveStatus { saved, handedOff, cancelled, failed }

typedef PickedText = ({PickTextStatus status, String? text});

/// Файловый обмен для резервной копии. Весь код плагинов собран здесь: остальное приложение их не знает.
class FileIo {
  const FileIo._();

  static const backupMime = 'application/vnd.eugggeneee.journal';

  /// Android записывает байты через системный диалог создания документа.
  /// На iOS «Поделиться» также позволяет сохранить файл в «Файлы».
  static Future<BackupSaveStatus> saveBackup(
    String name,
    String content, {
    required Rect origin,
  }) async {
    try {
      final bytes = Uint8List.fromList(utf8.encode(content));
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        final destination = await FilePicker.platform.saveFile(
          fileName: name,
          bytes: bytes,
        );
        return destination == null
            ? BackupSaveStatus.cancelled
            : BackupSaveStatus.saved;
      }
      final file = XFile.fromData(bytes, mimeType: backupMime, name: name);
      final result = await SharePlus.instance.share(
        ShareParams(
          files: [file],
          fileNameOverrides: [name],
          sharePositionOrigin: origin,
        ),
      );
      // Системное меню не сообщает, был ли файл действительно записан.
      return result.status == ShareResultStatus.dismissed
          ? BackupSaveStatus.cancelled
          : BackupSaveStatus.handedOff;
    } catch (_) {
      return BackupSaveStatus.failed;
    }
  }

  /// Ограничивает Dart-буфер до декодирования; метаданные не считаются
  /// надёжными, поэтому фактически прочитанный размер тоже проверяется.
  static Future<PickedText> pickText({required int maxBytes}) async {
    try {
      final result = await FilePicker.platform.pickFiles(
        // Облачные провайдеры не всегда объявляют MIME для .journal. Фильтруем
        // имя сами, а содержимое проверяет хранилище до изменения данных.
        type: FileType.any,
        withData: false,
        withReadStream: true,
      );
      if (result == null || result.files.isEmpty) {
        return (status: PickTextStatus.cancelled, text: null);
      }

      final file = result.files.first;
      final name = file.name.toLowerCase();
      if (!name.endsWith('.journal') && !name.endsWith('.json')) {
        return (status: PickTextStatus.wrongType, text: null);
      }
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
