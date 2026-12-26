import 'package:delivery_intelligence/core/config/app_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  AppConfig config(AppEnvironment env, String url) => AppConfig(environment: env, apiBaseUrl: Uri.parse(url));

  test('dev aceita HTTP só para hosts locais (emulador e simulador)', () {
    expect(config(AppEnvironment.dev, 'http://10.0.2.2:8080').apiBaseUrl.port, 8080);
    expect(config(AppEnvironment.dev, 'http://localhost:8080').environment, AppEnvironment.dev);
    expect(() => config(AppEnvironment.dev, 'http://192.168.0.10:8080'), throwsStateError);
  });

  test('staging e prod exigem HTTPS, mesmo para host local', () {
    for (final env in [AppEnvironment.staging, AppEnvironment.prod]) {
      expect(() => config(env, 'http://api.example.com'), throwsStateError);
      expect(() => config(env, 'http://localhost:8080'), throwsStateError);
      expect(config(env, 'https://api.example.com').apiBaseUrl.scheme, 'https');
    }
  });

  test('URL com credenciais, query ou relativa é recusada', () {
    expect(() => config(AppEnvironment.prod, 'https://user:pass@api.example.com'), throwsStateError);
    expect(() => config(AppEnvironment.prod, 'https://api.example.com?x=1'), throwsStateError);
    expect(() => config(AppEnvironment.prod, '/api'), throwsStateError);
  });

  test('padrão sem --dart-define é dev apontando para o emulador Android', () {
    final defaults = AppConfig.fromEnvironment();
    expect(defaults.environment, AppEnvironment.dev);
    expect(defaults.apiBaseUrl.host, '10.0.2.2');
  });

  test('certificado local: só em dev, em depuração e com HTTPS num IP privado', () {
    AppConfig local(AppEnvironment env, String url, {bool debug = true}) =>
        AppConfig(environment: env, apiBaseUrl: Uri.parse(url), devApiCertificate: const [1], debugBuild: debug);
    for (final ip in ['192.168.0.10', '10.1.2.3', '172.20.10.2']) {
      expect(local(AppEnvironment.dev, 'https://$ip:8443').devApiCertificate, isNotNull);
    }
    expect(() => local(AppEnvironment.dev, 'https://192.168.0.10:8443', debug: false), throwsStateError);
    expect(() => local(AppEnvironment.staging, 'https://192.168.0.10:8443'), throwsStateError);
    expect(() => local(AppEnvironment.prod, 'https://192.168.0.10:8443'), throwsStateError);
    for (final url in [
      'https://api.example.com',
      'https://172.32.0.1',
      'https://10.evil.com',
      'http://localhost:8080',
    ]) {
      expect(() => local(AppEnvironment.dev, url), throwsStateError);
    }
    expect(AppConfig.fromEnvironment().devApiCertificate, isNull);
  });

  test('mapa: chave só em dev; provedor é a Stadia ou um servidor local de testes', () {
    AppConfig map(AppEnvironment env, {String? key, String? url}) => AppConfig(
      environment: env,
      apiBaseUrl: Uri.parse('https://api.example.com'),
      mapApiKey: key,
      mapBaseUrl: url == null ? null : Uri.parse(url),
    );
    expect(map(AppEnvironment.dev, key: 'k').mapBaseUrl.host, 'tiles.stadiamaps.com');
    expect(map(AppEnvironment.dev, key: 'k', url: 'http://10.0.2.2:8099').mapBaseUrl.port, 8099);
    expect(() => map(AppEnvironment.staging, key: 'k'), throwsStateError);
    expect(() => map(AppEnvironment.prod, key: 'k'), throwsStateError);
    expect(() => map(AppEnvironment.prod, url: 'http://localhost:8099'), throwsStateError);
    for (final url in [
      'https://outro.example.com',
      'http://tiles.stadiamaps.com',
      'https://tiles.stadiamaps.com?api_key=k',
    ]) {
      expect(() => map(AppEnvironment.dev, key: 'k', url: url), throwsStateError);
    }
    expect(AppConfig.fromEnvironment().mapApiKey, isNull);
  });
}
