import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';

/// Faz [dio] confiar só no certificado público [der], usado pela API local no celular de testes (ADR-0012).
///
/// Vale para este cliente, não para o app: mapas e o resto seguem com a confiança do sistema. Nome, cadeia e validade são
/// conferidos como sempre; não há exceção para certificado inválido.
void trustOnly(Dio dio, List<int> der) {
  dio.httpClientAdapter = IOHttpClientAdapter(
    createHttpClient: () {
      final context = SecurityContext(withTrustedRoots: false)..setTrustedCertificatesBytes(_pem(der));
      return HttpClient(context: context)..idleTimeout = const Duration(seconds: 3);
    },
  );
}

/// PEM em todas as plataformas. A documentação do Dart pede DER no iOS, mas o Flutter 3.50 recusa DER lá (medido no
/// simulador em 26/12/2026).
List<int> _pem(List<int> der) =>
    ascii.encode('-----BEGIN CERTIFICATE-----\n${base64.encode(der)}\n-----END CERTIFICATE-----\n');
