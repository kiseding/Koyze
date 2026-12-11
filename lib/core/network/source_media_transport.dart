import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';

import 'source_pinned_transport.dart';
import 'source_request_policy.dart';

final class MediaTransferLimitException implements Exception {
  const MediaTransferLimitException(this.maximumBytes);

  final int maximumBytes;

  @override
  String toString() => 'Media response exceeds the configured byte limit';
}

final class MediaTransferHttpException implements Exception {
  const MediaTransferHttpException(this.statusCode);

  final int statusCode;
}

final class MediaTransferIncompleteException implements Exception {
  const MediaTransferIncompleteException({
    required this.received,
    required this.expected,
  });

  final int received;
  final int expected;

  @override
  String toString() =>
      'Media response truncated ($received of $expected bytes received)';
}

final class SourceMediaTransport {
  SourceMediaTransport({
    SourceStreamSandbox? sandbox,
    this.maximumBytes = 512 * 1024 * 1024,
    this.downloadBodyIdleTimeout = const Duration(minutes: 5),
    this.readBodyIdleTimeout = const Duration(seconds: 15),
  }) : _sandbox =
           sandbox ??
           SourceStreamSandbox(
             // Media URLs are still subject to the same public-address policy;
             // a CDN redirect or DNS result must never reach local networks.
             policy: SourceRequestPolicy(),
             transport: SourcePinnedTransport().call,
           );

  final SourceStreamSandbox _sandbox;
  final int maximumBytes;
  final Duration downloadBodyIdleTimeout;
  final Duration readBodyIdleTimeout;

  Future<int> download(
    String url,
    String destination, {
    required Map<String, String> headers,
    CancelToken? cancelToken,
    int? byteLimit,
  }) async {
    final limit = byteLimit == null || byteLimit > maximumBytes
        ? maximumBytes
        : byteLimit;
    final cancellation = SourceRequestCancellation();
    unawaited(
      cancelToken?.whenCancel.then((_) => cancellation.cancel('cancelled')),
    );
    final response = await _sandbox.open(Uri.parse(url), {
      'method': 'GET',
      'headers': headers,
      'timeout': const Duration(minutes: 5).inMilliseconds,
    }, cancellation: cancellation);
    RandomAccessFile? output;
    var completed = false;
    try {
      final status = response.statusCode;
      if (status == null || status < 200 || status >= 300) {
        throw MediaTransferHttpException(status ?? 0);
      }
      final declared = int.tryParse(response.header('content-length') ?? '');
      if (declared != null && declared > limit) {
        throw MediaTransferLimitException(limit);
      }
      output = await File(destination).open(mode: FileMode.write);
      var received = 0;
      await for (final chunk in response.body.timeout(
        downloadBodyIdleTimeout,
        onTimeout: (sink) => sink.addError(
          const SourceRequestPolicyException(
            'timeout',
            'Source response body stalled',
          ),
        ),
      )) {
        if (cancelToken?.isCancelled == true) {
          throw cancelToken!.cancelError!;
        }
        if (chunk.length > limit - received) {
          throw MediaTransferLimitException(limit);
        }
        received += chunk.length;
        await output.writeFrom(chunk);
      }
      final encoding = response.header('content-encoding')?.trim().toLowerCase();
      final identityTransfer =
          encoding == null || encoding.isEmpty || encoding == 'identity';
      if (identityTransfer &&
          declared != null &&
          declared > 0 &&
          received < declared) {
        throw MediaTransferIncompleteException(
          received: received,
          expected: declared,
        );
      }
      await output.flush();
      completed = true;
      return received;
    } finally {
      await output?.close();
      response.close();
      if (!completed) {
        final partial = File(destination);
        if (await partial.exists()) await partial.delete();
      }
    }
  }

  Future<List<int>> read(
    String url, {
    required Map<String, String> headers,
    required int maximumBytes,
    int? requiredStatusCode,
    Map<String, String>? responseHeaders,
  }) async {
    final response = await _sandbox.open(Uri.parse(url), {
      'method': 'GET',
      'headers': headers,
      'timeout': const Duration(seconds: 15).inMilliseconds,
    });
    try {
      final status = response.statusCode;
      if (status == null || status < 200 || status >= 300) {
        throw MediaTransferHttpException(status ?? 0);
      }
      if (requiredStatusCode != null && status != requiredStatusCode) {
        throw MediaTransferHttpException(status);
      }
      if (responseHeaders != null) {
        final range = response.header('content-range');
        if (range != null) responseHeaders['content-range'] = range;
      }
      final declared = int.tryParse(response.header('content-length') ?? '');
      if (declared != null && declared > maximumBytes) {
        throw MediaTransferLimitException(maximumBytes);
      }
      final bytes = <int>[];
      await for (final chunk in response.body.timeout(
        readBodyIdleTimeout,
        onTimeout: (sink) => sink.addError(
          const SourceRequestPolicyException(
            'timeout',
            'Source response body stalled',
          ),
        ),
      )) {
        if (chunk.length > maximumBytes - bytes.length) {
          throw MediaTransferLimitException(maximumBytes);
        }
        bytes.addAll(chunk);
      }
      return bytes;
    } finally {
      response.close();
    }
  }
}
