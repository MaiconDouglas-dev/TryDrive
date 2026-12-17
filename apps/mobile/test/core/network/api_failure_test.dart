import 'package:delivery_intelligence/core/network/api_failure.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_adapter.dart';

void main() {
  Future<ApiFailure> failureFor(ResponseBody body) async {
    final dio = fakeDio(FakeAdapter((_) async => body));
    try {
      await dio.get<Object?>('/x');
    } on DioException catch (e) {
      return ApiFailure.from(e);
    }
    fail('esperava erro');
  }

  test('Problem Details vira falha tipada com o code estável', () async {
    final conflict = await failureFor(problem(409, 'RELAXATION_OUTDATED', extra: {'routeRevision': 7}));
    expect(conflict, isA<ConflictFailure>().having((f) => f.code, 'code', 'RELAXATION_OUTDATED'));

    final invalid = await failureFor(problem(400, 'INVALID_INPUT', extra: {'field': 'currentPosition'}));
    expect(invalid, isA<ValidationFailure>().having((f) => f.field, 'field', 'currentPosition'));

    final plan = await failureFor(problem(403, 'ENTITLEMENT_EXCEEDED', extra: {'limit': 30}));
    expect(plan, isA<ForbiddenFailure>().having((f) => f.limit, 'limit', 30));

    expect(await failureFor(problem(404, 'NOT_FOUND')), isA<NotFoundFailure>());
    expect(await failureFor(problem(422, 'OUTSIDE_COVERAGE')), isA<RuleViolationFailure>());
    expect(await failureFor(problem(500, 'INTERNAL_ERROR')), isA<ServerFailure>());
  });

  test('429 e 503 trazem o Retry-After e são transitórios', () async {
    final limited = await failureFor(
      problem(
        429,
        'OPTIMIZATION_DAILY_LIMIT',
        headers: {
          'retry-after': ['60'],
        },
      ),
    );
    expect(limited, isA<RateLimitedFailure>().having((f) => f.retryAfter, 'retryAfter', const Duration(seconds: 60)));
    expect(limited.isTransient, isTrue);

    final unavailable = await failureFor(
      problem(
        503,
        'ROUTING_UNAVAILABLE',
        headers: {
          'retry-after': ['30'],
        },
      ),
    );
    expect(
      unavailable,
      isA<UnavailableFailure>().having((f) => f.retryAfter, 'retryAfter', const Duration(seconds: 30)),
    );
  });

  test('erros de rede e timeout viram falhas transitórias sem resposta', () {
    final request = RequestOptions(path: '/x');
    expect(ApiFailure.from(DioException.connectionError(requestOptions: request, reason: 'x')), isA<NetworkFailure>());
    expect(
      ApiFailure.from(DioException.connectionTimeout(timeout: Duration.zero, requestOptions: request)),
      isA<TimeoutFailure>(),
    );
    expect(ApiFailure.from(DioException.badCertificate(requestOptions: request)), isA<InsecureConnectionFailure>());
    expect(ApiFailure.from(StateError('x')), isA<UnexpectedFailure>());
  });

  test('corpo que não é Problem Details não quebra o mapeamento', () async {
    final failure = await failureFor(ResponseBody.fromString('<html>gateway</html>', 502));
    expect(failure, isA<ServerFailure>().having((f) => f.code, 'code', isNull));
  });
}
