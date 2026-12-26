import 'package:flutter/foundation.dart' show kReleaseMode;

/// Ambiente de execução. Valores vêm de `--dart-define-from-file=config/<ambiente>.json`; nenhum segredo fica aqui.
enum AppEnvironment { dev, staging, prod }

/// Configuração imutável do app, validada na inicialização.
///
/// Regra de segurança: só `dev` aceita HTTP sem TLS, e apenas para hosts locais (emulador Android `10.0.2.2`,
/// simulador iOS `localhost`). `staging` e `prod` exigem HTTPS; uma configuração errada derruba o app na partida
/// em vez de mandar tokens em texto claro.
class AppConfig {
  AppConfig({
    required this.environment,
    required this.apiBaseUrl,
    this.connectTimeout = const Duration(seconds: 10),
    this.receiveTimeout = const Duration(seconds: 20),
    this.sendTimeout = const Duration(seconds: 20),
    this.googleServerClientId,
    this.appleSignInEnabled = false,
    this.mapApiKey,
    Uri? mapBaseUrl,
  }) : mapBaseUrl = mapBaseUrl ?? Uri.parse('https://tiles.stadiamaps.com') {
    _validate();
  }

  /// Lê `APP_ENV` e `API_BASE_URL` definidos em tempo de compilação.
  factory AppConfig.fromEnvironment() {
    const env = String.fromEnvironment('APP_ENV', defaultValue: 'dev');
    const url = String.fromEnvironment('API_BASE_URL', defaultValue: 'http://10.0.2.2:8080');
    final environment = AppEnvironment.values.where((e) => e.name == env).firstOrNull;
    if (environment == null) {
      throw StateError('APP_ENV inválido: use dev, staging ou prod.');
    }
    const google = String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID');
    const apple = bool.fromEnvironment('APPLE_SIGN_IN');
    const mapKey = String.fromEnvironment('STADIA_API_KEY');
    const mapUrl = String.fromEnvironment('MAP_BASE_URL');
    return AppConfig(
      environment: environment,
      apiBaseUrl: Uri.parse(url),
      googleServerClientId: google.isEmpty ? null : google,
      appleSignInEnabled: apple,
      mapApiKey: mapKey.isEmpty ? null : mapKey,
      mapBaseUrl: mapUrl.isEmpty ? null : Uri.parse(mapUrl),
    );
  }

  static const localHosts = {'localhost', '127.0.0.1', '10.0.2.2', '::1'};

  final AppEnvironment environment;
  final Uri apiBaseUrl;
  final Duration connectTimeout;
  final Duration receiveTimeout;
  final Duration sendTimeout;

  /// Client ID "Web" do Google (público, não é segredo): o ID token sai com ele como audiência, que o backend confere.
  /// Sem ele o botão do Google não aparece.
  final String? googleServerClientId;

  /// Sign in with Apple só com a capability configurada na conta Apple Developer (pendência do PO). Sem isso, oculto.
  final bool appleSignInEnabled;

  /// Chave de desenvolvimento do mapa de fundo, de um arquivo local ignorado pelo Git (`config/map.local.json`). Fica
  /// dentro do app e pode ser extraída: use uma chave só de testes. Sem ela, "Ajustar no mapa" não aparece. O plano
  /// gratuito só cobre desenvolvimento e teste; por isso é recusada fora de `dev`.
  final String? mapApiKey;

  /// Provedor do mapa. Em `dev`, também um servidor local que imita o provedor nos testes.
  final Uri mapBaseUrl;

  bool get isProduction => environment == AppEnvironment.prod;

  /// Ferramentas de desenvolvimento (diagnóstico, catálogo de componentes): só em dev e nunca num build de release.
  bool get devToolsEnabled => environment == AppEnvironment.dev && !kReleaseMode;

  void _validate() {
    if (mapApiKey != null && environment != AppEnvironment.dev) {
      throw StateError('STADIA_API_KEY só é aceita em dev: o plano gratuito não cobre uso comercial.');
    }
    final localMap =
        environment == AppEnvironment.dev && mapBaseUrl.scheme == 'http' && localHosts.contains(mapBaseUrl.host);
    final stadia = mapBaseUrl.scheme == 'https' && mapBaseUrl.host == 'tiles.stadiamaps.com';
    if (!(stadia || localMap) || mapBaseUrl.userInfo.isNotEmpty || mapBaseUrl.hasQuery) {
      throw StateError('MAP_BASE_URL precisa ser a da Stadia Maps ou um servidor local em dev.');
    }
    if (!apiBaseUrl.hasScheme || apiBaseUrl.host.isEmpty) {
      throw StateError('API_BASE_URL precisa ser uma URL absoluta.');
    }
    if (apiBaseUrl.userInfo.isNotEmpty || apiBaseUrl.hasQuery) {
      throw StateError('API_BASE_URL não pode conter credenciais nem query.');
    }
    final https = apiBaseUrl.scheme == 'https';
    final localHttp = apiBaseUrl.scheme == 'http' && localHosts.contains(apiBaseUrl.host);
    if (environment == AppEnvironment.dev ? !(https || localHttp) : !https) {
      throw StateError(
        'API_BASE_URL de ${environment.name} precisa de HTTPS '
        '(HTTP só em dev e para host local).',
      );
    }
  }
}
