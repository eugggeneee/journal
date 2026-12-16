import 'dart:async';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// Invalid source response, not an ordinary absence of a published resource.
final class RejectedResponse implements Exception {
  const RejectedResponse(this.message);
  final String message;
}

bool _redirect(int status) =>
    status == 301 ||
    status == 302 ||
    status == 303 ||
    status == 307 ||
    status == 308;

/// Only successful bodies are read; rejected or unused bodies are cancelled.
/// The entire transfer and redirect chain share one deadline.
Future<({int statusCode, Uint8List bytes})> boundedGet(
  http.Client client,
  Uri origin, {
  required Duration timeout,
  required int maxBytes,
  required String accept,
  Map<String, String> headers = const {},
  void Function(Map<String, String>)? responseHeaders,
  bool strictPath = false,
}) {
  final abort = Completer<void>();
  void cancel() {
    if (!abort.isCompleted) abort.complete();
  }

  void discard(Stream<List<int>> stream) {
    unawaited(stream.listen(null, onError: (Object _) {}).cancel());
  }

  Future<({int statusCode, Uint8List bytes})> receive() async {
    if (origin.scheme != 'https' || origin.userInfo.isNotEmpty) {
      throw const RejectedResponse('Небезопасный адрес источника');
    }

    var uri = origin;
    for (var hop = 0; hop <= 3; hop++) {
      final request =
          http.AbortableRequest('GET', uri, abortTrigger: abort.future)
            ..followRedirects = false
            ..headers.addAll(headers)
            ..headers['Accept'] = accept;
      final response = await client.send(request);
      if (abort.isCompleted) {
        discard(response.stream);
        throw TimeoutException('Истекло время ожидания источника');
      }
      final status = response.statusCode;
      if (_redirect(status)) {
        discard(response.stream);
        final location = response.headers['location'];
        final relative = location == null ? null : Uri.tryParse(location);
        final next = relative == null ? null : uri.resolveUri(relative);
        if (next == null ||
            next.scheme != 'https' ||
            next.host != origin.host ||
            (strictPath && (next.path != origin.path || next.hasQuery)) ||
            next.port != origin.port ||
            next.userInfo.isNotEmpty ||
            hop == 3) {
          throw const RejectedResponse(
            'Источник перенаправил запрос за разрешённые пределы',
          );
        }
        uri = next;
        continue;
      }

      responseHeaders?.call(response.headers);
      if (status != 200) {
        discard(response.stream);
        return (statusCode: status, bytes: Uint8List(0));
      }

      final length = response.contentLength;
      if (length != null && length > maxBytes) {
        cancel();
        discard(response.stream);
        throw const RejectedResponse('Ответ источника слишком большой');
      }

      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.stream) {
        if (abort.isCompleted) {
          throw TimeoutException('Истекло время ожидания источника');
        }
        if (chunk.length > maxBytes - bytes.length) {
          cancel();
          throw const RejectedResponse('Ответ источника слишком большой');
        }
        bytes.add(chunk);
      }
      return (statusCode: status, bytes: bytes.takeBytes());
    }
    throw const RejectedResponse('Слишком много перенаправлений');
  }

  return receive().timeout(
    timeout,
    onTimeout: () {
      cancel();
      throw TimeoutException('Истекло время ожидания источника');
    },
  );
}
