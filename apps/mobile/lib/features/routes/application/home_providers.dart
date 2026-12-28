import 'dart:async';

import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_providers.dart';
import '../../../core/api/generated/delivery_api.dart';
import '../data/routes_repository.dart';

/// Relógio do app (substituído nos testes de mudança de dia).
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Dia local de hoje (sem hora). Muda à meia-noite e ao voltar do segundo plano num dia diferente.
final localDayProvider = NotifierProvider<LocalDay, DateTime>(LocalDay.new);

class LocalDay extends Notifier<DateTime> {
  Timer? _midnight;

  @override
  DateTime build() {
    final now = ref.watch(clockProvider);
    final listener = AppLifecycleListener(onShow: () => _update(now));
    ref.onDispose(() {
      listener.dispose();
      _midnight?.cancel();
    });
    _armMidnight(now);
    return _dayOf(now());
  }

  void _update(DateTime Function() now) {
    final today = _dayOf(now());
    if (today != state) {
      state = today;
    }
    _armMidnight(now);
  }

  void _armMidnight(DateTime Function() now) {
    _midnight?.cancel();
    final current = now();
    final next = DateTime(current.year, current.month, current.day + 1);
    _midnight = Timer(next.difference(current) + const Duration(seconds: 1), () => _update(now));
  }

  static DateTime _dayOf(DateTime t) => DateTime(t.year, t.month, t.day);
}

/// Rotas do dia local (`GET /routes?from=&to=` com a mesma data). Some ao sair da conta.
final todayRoutesProvider = FutureProvider.autoDispose<List<RouteSummary>>(retry: (_, _) => null, (ref) {
  ref.watch(sessionGenerationProvider);
  final day = ref.watch(localDayProvider);
  return ref.watch(routesRepositoryProvider).listDay(day);
});

/// Uma rota com paradas e encomendas. A Home já a pede, e a tela da rota abre sem espera. É relida quando a lista do dia
/// é relida (atualização, paradas novas) e some ao sair da conta.
final routeDetailsProvider = FutureProvider.autoDispose.family<RouteDetails, String>(retry: (_, _) => null, (ref, id) {
  ref.watch(sessionGenerationProvider);
  ref.watch(todayRoutesProvider.select((routes) => routes.value));
  return ref.watch(routesRepositoryProvider).get(id);
});

/// Rota escolhida na Home para receber novas paradas. Com uma rota só, ela é a escolhida; com várias, o usuário
/// escolhe (nada entra em silêncio na primeira).
final selectedRouteProvider = NotifierProvider<SelectedRoute, String?>(SelectedRoute.new);

class SelectedRoute extends Notifier<String?> {
  @override
  String? build() {
    ref.watch(sessionGenerationProvider);
    ref.watch(localDayProvider);
    return null;
  }

  void select(String? id) => state = id;
}

/// A rota que recebe as paradas: a escolhida (se ainda existe hoje) ou a única do dia. Nula = escolher ou criar.
String? effectiveRouteId(List<RouteSummary> routes, String? selected) {
  if (selected != null && routes.any((r) => r.id == selected)) {
    return selected;
  }
  return routes.length == 1 ? routes.single.id : null;
}
