import 'dart:convert';

import 'package:delivery_intelligence/core/api/generated/delivery_api.dart';
import 'package:delivery_intelligence/core/network/api_failure.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_adapter.dart';

/// O cliente gerado (swagger_parser) contra respostas no formato real do backend: 201/202/204, UUID, datas, enums,
/// campos ausentes e Problem Details.
void main() {
  const routeId = '01a27b9e-f6ed-754f-84d6-cda8ab28984d';
  const runId = '01a27b9f-0000-7000-8000-000000000001';

  late FakeAdapter adapter;
  late DeliveryApi api;

  void serve(Future<ResponseBody> Function(RequestOptions) handler) {
    adapter = FakeAdapter(handler);
    api = DeliveryApi(fakeDio(adapter));
  }

  test('202 da otimização: UUID como texto, datas em UTC, enum conhecido, opcionais ausentes ficam nulos', () async {
    serve(
      (_) async => jsonBody(
        202,
        {
          'id': runId,
          'routeId': routeId,
          'kind': 'OPTIMIZE',
          'objective': 'DURATION',
          'status': 'QUEUED',
          'routeRevision': 4,
          'attempts': 0,
          'queuedAt': '2026-12-17T09:30:00-03:00',
        },
        headers: {
          'location': ['/api/v1/routes/$routeId/optimizations/$runId'],
          'retry-after': ['2'],
        },
      ),
    );
    final run = await api.optimization.optimizationCreate(
      routeId: routeId,
      idempotencyKey: 'key-00000001',
      body: const Request(
        objective: 'DURATION',
        approvals: [Approval(stopId: routeId, constraint: 'WINDOW_ALREADY_CLOSED', routeRevision: 4)],
      ),
    );

    expect(run.id, runId);
    expect(run.status, RunViewStatus.queued);
    expect(run.queuedAt, DateTime.utc(2026, 12, 17, 12, 30));
    expect(run.proposal, isNull);
    expect(run.startedAt, isNull);

    final sent = adapter.requests.single;
    expect(sent.method, 'POST');
    expect(sent.path, '/api/v1/routes/$routeId/optimizations');
    expect(sent.headers['Idempotency-Key'], 'key-00000001');
    final raw = sent.data; // o cliente gerado já serializa o corpo
    final body = (raw is String ? jsonDecode(raw) : raw) as Map<String, Object?>;
    expect(body['approvals'], [
      {'stopId': routeId, 'constraint': 'WINDOW_ALREADY_CLOSED', 'routeRevision': 4},
    ]);
    expect(body.containsKey('currentPosition'), isFalse); // opcional nulo não é enviado
  });

  test('status novo do backend não quebra o app (enum preservado como desconhecido)', () async {
    serve((_) async => jsonBody(200, {'id': runId, 'status': 'PAUSED_BY_SERVER'}));
    final run = await api.optimization.optimizationGet(routeId: routeId, optimizationId: runId);
    expect(run.status, isA<RunViewStatusUnknown>());
    expect(run.status!.toJson(), 'PAUSED_BY_SERVER');
  });

  test('201 da importação e 204 da exclusão de memória', () async {
    serve(
      (r) async => r.method == 'DELETE'
          ? empty(204)
          : jsonBody(201, {
              'id': routeId,
              'source': 'PASTE',
              'createdAt': '2026-12-17T12:00:00Z',
              'readyToCommit': false,
              'blockers': ['LOCATION_PENDING'],
              'geoStats': {'PENDING': 3},
              'version': 0,
            }),
    );
    final batch = await api.addressImport.importCreate(
      body: const CreateRequest(source: 'PASTE', text: '#P1 Rua Teste, 1'),
    );
    expect(batch.readyToCommit, isFalse);
    expect(batch.blockers, ['LOCATION_PENDING']);
    expect(batch.geoStats, {'PENDING': 3});

    await api.addressMemory.addressMemoryDelete(id: routeId);
    expect(adapter.requests.last.method, 'DELETE');
  });

  test('status fora do contrato e Problem Details viram ApiFailure tipada', () async {
    serve((_) async => problem(409, 'IDEMPOTENCY_KEY_REUSED'));
    final failure = await api.optimization
        .optimizationCreate(routeId: routeId, idempotencyKey: 'key-00000001')
        .then<ApiFailure?>((_) => null, onError: ApiFailure.from);
    expect(failure, isA<ConflictFailure>().having((f) => f.code, 'code', 'IDEMPOTENCY_KEY_REUSED'));
  });

  test('operações públicas e protegidas chegam marcadas para o interceptor de sessão', () async {
    serve((r) async => jsonBody(200, {'accessToken': 'a', 'refreshToken': 'r'}));
    await api.auth.authLogin(
      body: const LoginRequest(email: 'teste@example.test', password: 'x'),
    );
    expect(adapter.requests.last.extra['openapi.security'], isEmpty);

    serve((r) async => jsonBody(200, <Object>[]));
    await api.entitlement.entitlementPlans();
    expect(adapter.requests.last.extra['openapi.security'], isNotEmpty);
  });
}
