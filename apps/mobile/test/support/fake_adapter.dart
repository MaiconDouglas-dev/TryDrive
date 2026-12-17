import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

/// Servidor HTTP falso para testes: responde por função e registra cada requisição recebida.
class FakeAdapter implements HttpClientAdapter {
  FakeAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions request) handler;
  final List<RequestOptions> requests = [];

  /// Authorization no momento do envio (RequestOptions é mutável e reaproveitado nas repetições).
  final List<Object?> sentAuthorization = [];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) {
    requests.add(options);
    sentAuthorization.add(options.headers['Authorization']);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody jsonBody(int status, Object? body, {Map<String, List<String>> headers = const {}}) =>
    ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
        ...headers,
      },
    );

ResponseBody problem(
  int status,
  String code, {
  Map<String, List<String>> headers = const {},
  Map<String, Object?> extra = const {},
}) => ResponseBody.fromString(
  jsonEncode({'type': 'about:blank', 'status': status, 'code': code, ...extra}),
  status,
  headers: {
    Headers.contentTypeHeader: ['application/problem+json'],
    ...headers,
  },
);

ResponseBody empty(int status) => ResponseBody.fromString('', status);

Dio fakeDio(FakeAdapter adapter) => Dio(BaseOptions(baseUrl: 'https://api.test'))..httpClientAdapter = adapter;
