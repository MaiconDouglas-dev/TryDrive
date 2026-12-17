import 'package:delivery_intelligence/core/api/generated/delivery_api.dart';
import 'package:flutter_test/flutter_test.dart';

/// O backend envia `null` explícito em campo opcional; o cliente gerado não pode quebrar com enum nulo
/// (achado no teste de contrato real do 3.1.4: sessão aberta sem plataforma derrubava a lista de sessões).
void main() {
  test('enum nulo vira null em vez de exceção', () {
    final session = SessionView.fromJson({'id': 's1', 'platform': null, 'current': true});
    expect(session.platform, isNull);
    final profile = ProfileResponse.fromJson({'navApp': null, 'theme': null});
    expect(profile.navApp, isNull);
    expect(profile.theme, isNull);
  });

  test('enum presente continua sendo lido', () {
    expect(SessionView.fromJson({'platform': 'IOS'}).platform, SessionViewPlatform.ios);
  });
}
