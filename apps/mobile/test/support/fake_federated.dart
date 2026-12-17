import 'package:delivery_intelligence/features/auth/data/federated_sign_in.dart';

/// Provedores Google/Apple falsos: devolvem tokens fixos (ou `null`, como se o usuário cancelasse).
class FakeFederated implements FederatedSignIn {
  FakeFederated({this.googleToken, this.appleToken, this.appleCode, this.available = true});

  final String? googleToken;
  final String? appleToken;
  final String? appleCode;
  final bool available;
  String? appleNonce;

  @override
  bool isAvailable(FederatedProvider provider) => available;

  @override
  Future<String?> google() async => googleToken;

  @override
  Future<AppleAuthorization?> apple(String rawNonce) async {
    appleNonce = rawNonce;
    final token = appleToken;
    return token == null ? null : AppleAuthorization(idToken: token, authorizationCode: appleCode);
  }
}
