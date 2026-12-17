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
}
