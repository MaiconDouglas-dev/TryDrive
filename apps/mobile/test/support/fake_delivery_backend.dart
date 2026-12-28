import 'dart:convert';

import 'package:dio/dio.dart';

import 'fake_adapter.dart';

/// Servidor falso de rotas e importação (ciclo 3.2.1), com estado: cria lotes, localiza linhas a cada consulta,
/// cria rotas e liga lotes. Os testes trocam respostas pontuais por [override]. Dados sempre sintéticos.
class FakeDeliveryBackend {
  FakeDeliveryBackend({this.today = '2026-12-17'});

  String today;
  final List<Map<String, Object?>> routes = [];
  final Map<String, Map<String, Object?>> batches = {};

  /// Quantas consultas `GET /imports/{id}` até as linhas saírem de `PENDING`.
  int pollsUntilLocated = 1;

  /// Estado final de cada linha depois da localização (padrão `LOCATED`).
  String Function(int lineNo) finalGeo = (_) => 'LOCATED';

  /// Linhas que o servidor marca para revisão (`NEEDS_REVIEW` com o problema dado).
  Map<int, String> reviewIssues = {};

  /// `GET /routes` responde 503 enquanto ligado (falha na listagem do dia).
  bool failRouteLists = false;

  /// Lotes não associados permitidos por conta (`IMPORT_LIMIT_REACHED` a partir daí), como no servidor.
  int maxOpenBatches = 20;

  /// `Idempotency-Key` de `POST /routes` → rota criada (repetir a chave devolve a mesma rota).
  final Map<String, String> routeKeys = {};

  /// Linhas que o servidor deixa sem grupo (viram paradas individuais e contam em `stats.stops`).
  Set<int> ungroupedLines = {};

  /// Lote sem encomenda ativa fica bloqueado (`NO_ACTIVE_LINES`), como no servidor depois da CTO REVIEW 012.
  /// Falso reproduz o servidor antigo, que o dava como pronto.
  bool emptyBlocker = true;

  /// Grupos de duas ou mais linhas esperam a decisão da pessoa (`NEEDS_CONFIRMATION`), como no servidor sem prova
  /// geográfica.
  bool groupsNeedConfirmation = false;

  /// Candidatos de localização de cada linha (`geo.candidates`).
  Map<int, List<Map<String, Object?>>> candidates = {};

  /// Avisos de `PUT …/location`.
  List<String> locationWarnings = [];

  /// Resposta pontual: devolva algo para substituir o comportamento normal, ou null para seguir.
  Future<ResponseBody?> Function(RequestOptions request)? override;

  /// Tentativa que ligou cada lote (ADR-0011): `chave|rota|versão|política`. Sem entrada: lote de antes da mudança.
  final Map<String, String> commitIntents = {};

  int _ids = 0;
  final Map<String, int> _polls = {};

  Future<ResponseBody> handle(RequestOptions r) async {
    final custom = await override?.call(r);
    if (custom != null) {
      return custom;
    }
    return handleDefault(r);
  }

  /// Comportamento normal, sem [override] (para gravar e depois perder a resposta).
  Future<ResponseBody> handleDefault(RequestOptions r) async {
    final path = r.path;
    if (r.method == 'GET' && path == '/api/v1/routes') {
      if (failRouteLists) {
        return problem(503, 'UNAVAILABLE');
      }
      final from = r.queryParameters['from'];
      return jsonBody(200, [
        for (final route in routes)
          if (route['serviceDate'] == from) _summary(route),
      ]);
    }
    if (r.method == 'POST' && path == '/api/v1/routes') {
      final body = _body(r);
      final key = r.headers['Idempotency-Key'] as String?;
      if (key != null && routeKeys.containsKey(key)) {
        final original = routes.firstWhere((x) => x['id'] == routeKeys[key]);
        return original['serviceDate'] == body['serviceDate']
            ? jsonBody(201, _details(original))
            : problem(409, 'IDEMPOTENCY_KEY_REUSED');
      }
      final route = {
        'id': 'route-${++_ids}',
        'serviceDate': body['serviceDate'],
        'name': 'Rota ${_br(body['serviceDate'] as String)}',
        'createdAt': DateTime.utc(2026, 12, 17, 8, _ids).toIso8601String(),
        'stops': 0,
        'parcels': 0,
      };
      routes.add(route);
      if (key != null) {
        routeKeys[key] = route['id']! as String;
      }
      return jsonBody(201, _details(route));
    }
    if (r.method == 'GET' && path.startsWith('/api/v1/routes/')) {
      final route = routes.firstWhere((x) => x['id'] == path.split('/').last);
      return jsonBody(200, _details(route));
    }
    final commit = RegExp(r'^/api/v1/routes/([^/]+)/imports/([^/]+)/commit$').firstMatch(path);
    if (r.method == 'POST' && commit != null) {
      final route = routes.where((x) => x['id'] == commit.group(1)).firstOrNull;
      final batch = batches[commit.group(2)];
      if (route == null || batch == null) {
        return problem(404, 'NOT_FOUND');
      }
      final id = commit.group(2)!;
      final version = r.queryParameters['version'] as int?;
      final key = r.headers['Idempotency-Key'] as String?;
      if (version == null || key == null) {
        return problem(400, 'VALIDATION_FAILED');
      }
      final intent = '$key|${route['id']}|$version|${r.queryParameters['onDuplicateParcel']}';
      if (batch['committedRouteId'] != null) {
        return problem(409, _keyReused(id, key, intent) ? 'IDEMPOTENCY_KEY_REUSED' : 'IMPORT_ALREADY_COMMITTED');
      }
      if (version != batch['version']) {
        return problem(409, 'VERSION_CONFLICT');
      }
      final view = _batch(id);
      if (view['readyToCommit'] != true) {
        return problem(409, 'IMPORT_NOT_READY', extra: {'blockers': view['blockers']});
      }
      batch['committedRouteId'] = route['id'];
      batch['version'] = version + 1;
      commitIntents[id] = intent;
      final groups = (batch['stopGroups'] as List).length;
      final parcels = (batch['lines'] as List).where((l) => (l as Map)['resolution'] != 'IGNORED').length;
      route['stops'] = (route['stops'] as int) + groups;
      route['parcels'] = (route['parcels'] as int) + parcels;
      return jsonBody(200, {
        'stopsCreated': groups,
        'parcelsCreated': parcels,
        'mergedIntoExistingStops': 0,
        'skippedDuplicateLineNos': <int>[],
        'route': _details(route),
      });
    }
    final recovery = RegExp(r'^/api/v1/imports/([^/]+)/commit-recovery$').firstMatch(path);
    if (r.method == 'POST' && recovery != null) {
      final id = recovery.group(1)!;
      final batch = batches[id];
      if (batch == null) {
        return problem(404, 'NOT_FOUND');
      }
      final body = _body(r);
      final key = r.headers['Idempotency-Key']! as String;
      final intent = '$key|${body['routeId']}|${body['version']}|${body['onDuplicateParcel']}';
      if (batch['committedRouteId'] != null) {
        return _keyReused(id, key, intent)
            ? problem(409, 'IDEMPOTENCY_KEY_REUSED')
            : jsonBody(200, {
                'outcome': 'COMMITTED',
                'committedRouteId': batch['committedRouteId'],
                'attempt': switch (commitIntents[id]) {
                  null => 'UNKNOWN',
                  final won => won == intent ? 'OWN' : 'OTHER',
                },
                'batch': _batch(id),
              });
      }
      final version = body['version']! as int;
      if (version > (batch['version']! as int)) {
        return problem(409, 'VERSION_CONFLICT');
      }
      if (version == batch['version']) {
        batch['version'] = version + 1;
      }
      return jsonBody(200, {'outcome': 'NOT_APPLIED', 'committedRouteId': null, 'attempt': null, 'batch': _batch(id)});
    }
    if (r.method == 'POST' && path == '/api/v1/imports') {
      if (batches.values.where((b) => b['committedRouteId'] == null).length >= maxOpenBatches) {
        return problem(409, 'IMPORT_LIMIT_REACHED');
      }
      final text = _body(r)['text'] as String;
      final id = 'batch-${++_ids}';
      final lines = text.split('\n');
      batches[id] = {
        'id': id,
        'source': 'PASTE',
        'lines': [
          for (final (i, raw) in lines.indexed)
            {
              'lineNo': i + 1,
              'raw': raw,
              'rawTruncated': false,
              'fields': _fields(raw),
              'issues': [
                if (reviewIssues[i + 1] != null)
                  {'code': reviewIssues[i + 1], 'severity': 'CORRECTABLE', 'acceptable': true},
              ],
              'status': reviewIssues[i + 1] != null ? 'NEEDS_REVIEW' : 'OK',
              'resolution': 'PENDING',
              'standalone': false,
              'stopGroup': 1,
              'geo': {'status': 'PENDING', 'attempts': 0},
            },
        ],
        'committedRouteId': null,
        'version': 0,
      };
      _polls[id] = 0;
      return jsonBody(201, _batch(id));
    }
    final retry = RegExp(r'^/api/v1/imports/([^/]+)/geocoding/retry$').firstMatch(path);
    if (r.method == 'POST' && retry != null) {
      final id = retry.group(1)!;
      for (final line in batches[id]!['lines'] as List) {
        final geo = (line as Map)['geo'] as Map;
        if (geo['status'] == 'FAILED') {
          geo['status'] = 'PENDING';
        }
      }
      finalGeo = (_) => 'LOCATED';
      _polls[id] = 0;
      return jsonBody(200, _batch(id));
    }
    final place = RegExp(r'^/api/v1/imports/([^/]+)/lines/(\d+)/location$').firstMatch(path);
    if (r.method == 'PUT' && place != null) {
      final b = batches[place.group(1)!]!;
      final lineNo = int.parse(place.group(2)!);
      final body = _body(r);
      if (b['committedRouteId'] != null) {
        return problem(409, 'IMPORT_ALREADY_COMMITTED');
      }
      if (body['version'] != null && body['version'] != b['version']) {
        return problem(409, 'VERSION_CONFLICT');
      }
      final target = _line(b, lineNo);
      final geo = target['geo'] as Map;
      if (body['lat'] != null) {
        double stored(String key) => double.parse((body[key]! as num).toStringAsFixed(6));
        target['geo'] = {
          ...geo,
          'status': 'MANUAL',
          'reasons': ['USER_PIN'],
          'location': {'lat': stored('lat'), 'lng': stored('lng'), 'precision': 'MANUAL', 'source': 'MANUAL'},
        };
        b['version'] = (b['version'] as int) + 1;
        return jsonBody(200, {
          'location': {'lineNo': lineNo, 'geoStatus': 'MANUAL', 'source': 'MANUAL', 'batchVersion': b['version']},
          'warnings': locationWarnings,
        });
      }
      final chosen = (geo['candidates'] as List? ?? const [])
          .cast<Map<String, Object?>>()
          .where((c) => c['rank'] == body['candidateRank'])
          .firstOrNull;
      if (chosen == null) {
        return problem(404, 'NOT_FOUND');
      }
      target['geo'] = {
        ...geo,
        'status': 'LOCATED',
        'reasons': ['USER_SELECTED_CANDIDATE'],
        'location': {'lat': chosen['lat'], 'lng': chosen['lng'], 'source': 'CANDIDATE'},
      };
      b['version'] = (b['version'] as int) + 1;
      return jsonBody(200, {
        'location': {'lineNo': lineNo, 'geoStatus': 'LOCATED', 'source': 'CANDIDATE', 'batchVersion': b['version']},
        'warnings': locationWarnings,
      });
    }
    final line = RegExp(r'^/api/v1/imports/([^/]+)/lines/(\d+)$').firstMatch(path);
    if (r.method == 'PUT' && line != null) {
      final id = line.group(1)!;
      final b = batches[id];
      if (b == null) {
        return problem(404, 'NOT_FOUND');
      }
      final body = _body(r);
      if (body['version'] != null && body['version'] != b['version']) {
        return problem(409, 'VERSION_CONFLICT');
      }
      if (b['committedRouteId'] != null) {
        return problem(409, 'IMPORT_ALREADY_COMMITTED');
      }
      final target = _line(b, int.parse(line.group(2)!));
      target['standalone'] = body['standalone'] ?? target['standalone'];
      target['groupConfirmed'] = body['confirmGroup'] ?? target['groupConfirmed'] ?? false;
      final sameFields = body['text'] == null && jsonEncode(body['fields']) == jsonEncode(_filled(target['fields']));
      if (body['resolution'] == 'ACCEPTED' || body['resolution'] == 'PENDING') {
        target['resolution'] = body['resolution'];
        if (body['resolution'] == 'ACCEPTED') {
          target['status'] = 'WARNING';
        }
      } else if (body['resolution'] == 'FIXED' && sameFields) {
        target['resolution'] = 'FIXED'; // mesmo endereço: o local continua valendo
      } else if (body['resolution'] == 'IGNORED') {
        target['resolution'] = 'IGNORED';
        target['geo'] = {'status': 'IGNORED', 'attempts': 0};
      } else {
        target['resolution'] = 'FIXED';
        target['fields'] = body['text'] != null ? _fields(body['text'] as String) : body['fields'];
        target['issues'] = <Object?>[];
        target['status'] = 'OK';
        target['geo'] = {'status': 'PENDING', 'attempts': 0};
        _polls[id] = 0;
      }
      b['version'] = (b['version'] as int) + 1;
      return jsonBody(200, _batch(id));
    }
    final get = RegExp(r'^/api/v1/imports/([^/]+)$').firstMatch(path);
    if (r.method == 'GET' && get != null) {
      final id = get.group(1)!;
      if (!batches.containsKey(id)) {
        return problem(404, 'NOT_FOUND');
      }
      _polls[id] = (_polls[id] ?? 0) + 1;
      if (_polls[id]! >= pollsUntilLocated) {
        for (final line in batches[id]!['lines'] as List) {
          final geo = (line as Map)['geo'] as Map;
          if (geo['status'] == 'PENDING') {
            geo['status'] = finalGeo(line['lineNo'] as int);
            geo['candidates'] = candidates[line['lineNo']] ?? const <Object?>[];
          }
        }
      }
      return jsonBody(200, _batch(id));
    }
    return problem(404, 'NOT_FOUND');
  }

  bool _keyReused(String id, String key, String intent) =>
      (commitIntents[id]?.startsWith('$key|') ?? false) && commitIntents[id] != intent;

  Map<String, Object?> _batch(String id) {
    final b = batches[id]!;
    final all = (b['lines'] as List).cast<Map<String, Object?>>();
    final lines = all.where((l) => l['resolution'] != 'IGNORED').toList();
    final pending = lines.any((l) => const {'PENDING', 'PROCESSING'}.contains((l['geo'] as Map)['status']));
    final unlocated = lines.any((l) => !const {'LOCATED', 'MANUAL'}.contains((l['geo'] as Map)['status']));
    final needsReview = lines.any((l) => l['status'] == 'NEEDS_REVIEW');
    // Mesmo logradouro + número = mesma parada (como a chave textual confirmada pela geocodificação).
    final groups = <String, List<int>>{};
    final ungrouped = lines.where((l) => ungroupedLines.contains(l['lineNo'])).length;
    for (final l in lines) {
      if (ungroupedLines.contains(l['lineNo'])) {
        continue;
      }
      final f = l['fields'] as Map;
      final own = l['standalone'] == true ? '|${l['lineNo']}' : '';
      groups.putIfAbsent('${f['street']}|${f['number']}$own', () => []).add(l['lineNo'] as int);
    }
    String basis(List<int> group) => group.length == 1
        ? 'SINGLE'
        : !groupsNeedConfirmation
        ? 'GEO_CONFIRMED'
        : group.every((no) => _line(b, no)['groupConfirmed'] == true)
        ? 'USER_CONFIRMED'
        : 'NEEDS_CONFIRMATION';
    final blockers = [
      if (groups.values.any((g) => basis(g) == 'NEEDS_CONFIRMATION')) 'GROUP_NOT_CONFIRMED',
      if (needsReview) 'IMPORT_NOT_READY',
      if (unlocated && !pending) 'LOCATION_PENDING',
      if (emptyBlocker && lines.isEmpty) 'NO_ACTIVE_LINES',
    ];
    b['stopGroups'] = [
      for (final (i, g) in groups.values.indexed)
        {'stopGroup': i + 1, 'lineNos': g, 'parcels': g.length, 'basis': basis(g)},
    ];
    return {
      ...b,
      'createdAt': '2026-12-17T10:00:00Z',
      'stats': {
        'lines': all.length,
        'ok': lines.length,
        'warnings': 0,
        'needsReview': 0,
        'ignored': all.length - lines.length,
        'stops': groups.length + ungrouped,
      },
      'readyToCommit': !pending && blockers.isEmpty && b['committedRouteId'] == null,
      'blockers': pending ? <String>[] : blockers,
      'geoStats': <String, int>{},
    };
  }

  static Map<String, Object?> _line(Map<String, Object?> batch, int lineNo) =>
      (batch['lines'] as List).cast<Map<String, Object?>>().firstWhere((l) => l['lineNo'] == lineNo);

  static Map<String, Object?> _filled(Object? fields) => {
    for (final e in (fields as Map<String, Object?>? ?? const <String, Object?>{}).entries)
      if (e.value != null) e.key: e.value,
  };

  Map<String, Object?> _summary(Map<String, Object?> route) => {
    'id': route['id'],
    'serviceDate': route['serviceDate'],
    'name': route['name'],
    'createdAt': route['createdAt'],
    'status': route['status'] ?? 'PLANNING',
    'progress': {
      'stops': route['stops'],
      'stopsCompleted': 0,
      'parcels': route['parcels'],
      'delivered': route['delivered'] ?? 0,
      'failed': 0,
      'open': route['parcels'],
    },
  };

  Map<String, Object?> _details(Map<String, Object?> route) => {
    ..._summary(route),
    'endMode': 'OPEN',
    'nextStopId': route['nextStopId'],
    'stops': route['stopList'] ?? <Object?>[],
    'version': 0,
    'revision': 1,
  };

  /// Campos rotulados simples (`Logradouro: X | Número: Y`) ou "Rua X, 10" para as listas coladas dos testes.
  static Map<String, Object?> _fields(String raw) {
    final labeled = <String, String>{};
    for (final seg in raw.split('|')) {
      final i = seg.indexOf(':');
      if (i > 0) {
        labeled[seg.substring(0, i).trim()] = seg.substring(i + 1).trim();
      }
    }
    if (labeled.isNotEmpty) {
      return {
        'street': labeled['Logradouro'],
        'number': labeled['Número'],
        'complement': labeled['Complemento'],
        'city': labeled['Cidade'],
        'state': labeled['UF'],
        'postalCode': labeled['CEP'],
        'parcelId': labeled['Pedido'],
      };
    }
    final parts = raw.split(',');
    return {'street': parts.first.trim(), 'number': parts.length > 1 ? parts[1].trim() : null};
  }

  static Map<String, Object?> _body(RequestOptions r) =>
      (r.data is String ? jsonDecode(r.data as String) : r.data) as Map<String, Object?>;

  static String _br(String iso) {
    final p = iso.split('-');
    return '${p[2]}/${p[1]}/${p[0]}';
  }
}
