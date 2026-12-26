import 'dart:convert';
import 'dart:io';

import 'package:delivery_intelligence/core/api/api_providers.dart';
import 'package:delivery_intelligence/core/config/app_config.dart';
import 'package:delivery_intelligence/core/session/token_store.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// ADR-0012: confiança no certificado local, só nos clientes da API, com nome, cadeia e validade conferidos.
void main() {
  late Directory dir;

  void openssl(List<String> args) {
    final result = Process.runSync('openssl', args, workingDirectory: dir.path);
    if (result.exitCode != 0) {
      fail('openssl ${args.first}: ${result.stderr}');
    }
  }

  void authority(String name) {
    File('${dir.path}/ca.cnf').writeAsStringSync(
      '[req]\ndistinguished_name=dn\nx509_extensions=ca\nprompt=no\n[dn]\nCN=$name\n'
      '[ca]\nbasicConstraints=critical,CA:TRUE\nkeyUsage=critical,keyCertSign\n',
    );
    openssl(['ecparam', '-name', 'prime256v1', '-genkey', '-noout', '-out', '$name.key']);
    openssl([
      'req',
      '-x509',
      '-new',
      '-sha256',
      '-days',
      '2',
      '-key',
      '$name.key',
      '-config',
      'ca.cnf',
      '-out',
      '$name.pem',
    ]);
  }

  void leaf(String name, {required String ca, String san = 'IP:127.0.0.1', bool expired = false}) {
    File('${dir.path}/$name.cnf').writeAsStringSync('extendedKeyUsage=serverAuth\nsubjectAltName=$san\n');
    openssl(['ecparam', '-name', 'prime256v1', '-genkey', '-noout', '-out', '$name.key']);
    openssl(['req', '-new', '-key', '$name.key', '-subj', '/CN=api', '-config', 'ca.cnf', '-out', '$name.csr']);
    if (expired) {
      // `x509 -days` não aceita passado em todas as versões; `ca` recebe as datas.
      File('${dir.path}/index.txt').writeAsStringSync('');
      File('${dir.path}/emissor.cnf').writeAsStringSync(
        '[ca]\ndefault_ca=c\n[c]\nnew_certs_dir=.\ndatabase=index.txt\nserial=serial.txt\ndefault_md=sha256\n'
        'policy=p\n[p]\ncommonName=supplied\n',
      );
      File('${dir.path}/serial.txt').writeAsStringSync('08\n');
      openssl([
        ...['ca', '-batch', '-notext', '-config', 'emissor.cnf', '-cert', '$ca.pem', '-keyfile', '$ca.key'],
        ...['-startdate', '20260101000000Z', '-enddate', '20260102000000Z', '-extfile', '$name.cnf'],
        ...['-in', '$name.csr', '-out', '$name.pem'],
      ]);
      return;
    }
    openssl([
      ...['x509', '-req', '-sha256', '-days', '2', '-in', '$name.csr', '-CA', '$ca.pem', '-CAkey', '$ca.key'],
      ...['-set_serial', '7', '-extfile', '$name.cnf', '-out', '$name.pem'],
    ]);
  }

  List<int> der(String name) =>
      base64.decode(File('${dir.path}/$name.pem').readAsLinesSync().where((line) => !line.startsWith('-----')).join());

  setUpAll(() {
    dir = Directory.systemTemp.createTempSync('certificados');
    authority('local');
    authority('outra');
    leaf('certo', ca: 'local');
    leaf('outra_autoridade', ca: 'outra');
    leaf('outro_ip', ca: 'local', san: 'IP:127.0.0.2');
    leaf('vencido', ca: 'local', expired: true);
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  /// Servidor que recusa o primeiro token e aceita o renovado: a chamada usa os dois clientes da API.
  Future<(ProviderContainer, List<String>)> start(String certificate, {String? trusted}) async {
    final paths = <String>[];
    final server = await HttpServer.bindSecure(
      '127.0.0.1',
      0,
      SecurityContext()
        ..useCertificateChain('${dir.path}/$certificate.pem')
        ..usePrivateKey('${dir.path}/$certificate.key'),
    );
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      paths.add(request.uri.path);
      await request.drain<void>();
      final response = request.response..headers.contentType = ContentType.json;
      if (request.uri.path.endsWith('/auth/refresh')) {
        response.write('{"accessToken":"novo","refreshToken":"r2","tokenType":"Bearer","expiresIn":900}');
      } else if (request.headers.value('authorization') == 'Bearer novo') {
        response.write('{}');
      } else {
        response.statusCode = 401;
      }
      await response.close();
    }, onError: (_) {});
    final container = ProviderContainer(
      overrides: [
        appConfigProvider.overrideWithValue(
          AppConfig(
            environment: AppEnvironment.dev,
            apiBaseUrl: Uri.parse('https://127.0.0.1:${server.port}'),
            devApiCertificate: trusted == null ? null : der(trusted),
          ),
        ),
        tokenStoreProvider.overrideWithValue(
          InMemoryTokenStore(const SessionTokens(accessToken: 'velho', refreshToken: 'r1')),
        ),
      ],
    );
    addTearDown(container.dispose);
    return (container, paths);
  }

  test('certificado certo: a API e a renovação de sessão passam', () async {
    final (container, paths) = await start('certo', trusted: 'local');
    final response = await container.read(dioProvider).get<Object?>('/api/v1/me');
    expect(response.statusCode, 200);
    expect(paths, ['/api/v1/me', '/api/v1/auth/refresh', '/api/v1/me']);
  });

  for (final (name, certificate, trusted) in [
    ('sem configuração local', 'certo', null),
    ('de outra autoridade', 'outra_autoridade', 'local'),
    ('de outro IP', 'outro_ip', 'local'),
    ('vencido', 'vencido', 'local'),
  ]) {
    test('certificado $name: recusado antes de qualquer pedido', () async {
      final (container, paths) = await start(certificate, trusted: trusted);
      await expectLater(
        container.read(dioProvider).get<Object?>('/api/v1/me'),
        throwsA(isA<DioException>().having((e) => e.error, 'causa', isA<HandshakeException>())),
      );
      expect(paths, isEmpty);
    });
  }

  test('com o certificado local, a API não aceita nenhuma outra autoridade; os demais clientes não mudam', () async {
    final (container, _) = await start('certo', trusted: 'local');
    final base = container.read(appConfigProvider).apiBaseUrl;
    await container.read(dioProvider).get<Object?>('/api/v1/me');
    await expectLater(Dio().getUri<Object?>(base), throwsA(isA<DioException>()));
  });
}
