import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/api/api_providers.dart';
import '../../routes/application/home_providers.dart' show localDayProvider;
import '../data/customer_phone_store.dart';

/// Abre um endereço fora do app. Devolve se havia quem abrisse.
typedef ExternalLauncher = Future<bool> Function(Uri uri);

final externalLauncherProvider = Provider<ExternalLauncher>(
  (_) => (uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } on PlatformException {
      return false; // o erro traz o endereço, com o telefone: não é registrado
    }
  },
);

/// Telefones guardados hoje para a conta, por encomenda.
final customerPhonesProvider = AsyncNotifierProvider.autoDispose<CustomerPhones, Map<String, String>>(
  CustomerPhones.new,
  retry: (_, _) => null,
);

class CustomerPhones extends AsyncNotifier<Map<String, String>> {
  @override
  Future<Map<String, String>> build() async {
    ref.watch(sessionGenerationProvider);
    final day = ref.watch(localDayProvider);
    final store = ref.watch(customerPhoneStoreProvider);
    final account = await _account();
    return account == null ? const {} : store.load(account, day);
  }

  /// Lança se não gravou.
  Future<void> save(String parcelId, String phone) async {
    final generation = ref.read(sessionGenerationProvider);
    final account = await _account();
    if (account == null || !ref.mounted || generation != ref.read(sessionGenerationProvider)) {
      throw StateError('sem conta');
    }
    final phones = await ref
        .read(customerPhoneStoreProvider)
        .save(account, ref.read(localDayProvider), parcelId, phone);
    if (ref.mounted && generation == ref.read(sessionGenerationProvider)) {
      state = AsyncData(phones);
    }
  }

  Future<String?> _account() async => (await ref.read(tokenStoreProvider).read())?.tokens.accountId;
}
