import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_providers.dart';
import '../../address_entry/application/address_entry_controller.dart';
import '../../address_entry/domain/address_input.dart';
import '../../address_entry/domain/correction_match.dart';

/// Limite de paradas por rota do plano atual (`GET /me/entitlements`). Null enquanto não se sabe (sem rede, resposta
/// sem o valor): a leitura continua e o servidor confere na confirmação, como na digitação e na colagem.
final maxStopsProvider = FutureProvider.autoDispose<int?>(retry: (_, _) => null, (ref) async {
  ref.watch(sessionGenerationProvider);
  final mine = await ref.watch(deliveryApiProvider).entitlement.entitlementMine();
  final value = mine.entitlements?['route.max_stops'];
  return value is num ? value.toInt() : null;
});

/// Por que uma leitura não cabe na lista. Nada é truncado nem descartado: a pessoa decide o que fazer.
enum ScanLimit { lineTooLong, tooManyLines, tooManyChars, planStops }

/// Encomendas aceitas nesta sequência de leituras, em ordem. Só em memória e separadas do rascunho até
/// [ScanSession.integrate]; somem na troca de conta.
final scanSessionProvider = NotifierProvider<ScanSession, List<AddressInput>>(ScanSession.new);

class ScanSession extends Notifier<List<AddressInput>> {
  @override
  List<AddressInput> build() {
    ref.watch(sessionGenerationProvider);
    return const [];
  }

  List<String> _lines([AddressInput? next]) => [
    for (final line in ref.read(addressEntryProvider).preview.lines) line.text,
    for (final parcel in state) parcel.toLine(),
    ?next?.toLine(),
  ];

  /// Limite que [input] ultrapassaria somado ao rascunho e à sessão; null = cabe.
  ScanLimit? limitFor(AddressInput input, {int? maxStops}) {
    if (input.toLine().length > ImportLimits.maxLineChars) {
      return ScanLimit.lineTooLong;
    }
    final lines = _lines(input);
    final total = DraftPreview.of(lines.join('\n'));
    if (total.tooManyLines) {
      return ScanLimit.tooManyLines;
    }
    if (total.tooManyChars) {
      return ScanLimit.tooManyChars;
    }
    if (maxStops != null && stopRange(lines).min > maxStops) {
      return ScanLimit.planStops;
    }
    return null;
  }

  /// Com [input], a lista talvez passe de [maxStops] paradas, mas só o servidor sabe (grafias diferentes podem ser o
  /// mesmo lugar). Serve para avisar, nunca para bloquear.
  bool mayExceedStops(AddressInput input, int maxStops) => stopRange(_lines(input)).max > maxStops;

  /// Já há uma encomenda para este endereço no rascunho ou na sessão.
  bool repeated(AddressInput input) => _lines().any((line) => sameDelivery(input, line));

  /// Aceita uma encomenda. Falso (e nada muda) se ela está incompleta, não cabe ou o rascunho não pode mudar.
  bool add(AddressInput input, {int? maxStops}) {
    if (!ref.read(addressEntryProvider).acceptsScans ||
        input.validate().isNotEmpty ||
        limitFor(input, maxStops: maxStops) != null) {
      return false;
    }
    state = [...state, input];
    return true;
  }

  /// Tira só a última encomenda aceita nesta sessão; o rascunho anterior nunca é tocado.
  void undo() {
    if (state.isNotEmpty) {
      state = state.sublist(0, state.length - 1);
    }
  }

  void discard() => state = const [];

  /// Passa a sessão para o rascunho, uma única vez. Falso = o rascunho não pode mudar agora e a sessão continua aqui.
  bool integrate() {
    if (state.isEmpty) {
      return true;
    }
    if (!ref.read(addressEntryProvider.notifier).appendScanned([for (final parcel in state) parcel.toLine()])) {
      return false;
    }
    state = const [];
    return true;
  }
}
