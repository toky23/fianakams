import 'package:fianakams/core/errors/app_failure.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('associe chaque statut du contrat à un échec explicite', () {
    expect(AppFailure.fromApiResponse(400, {}), isA<ValidationFailure>());
    expect(AppFailure.fromApiResponse(401, {}), isA<SessionFailure>());
    expect(AppFailure.fromApiResponse(403, {}), isA<PermissionFailure>());
    expect(AppFailure.fromApiResponse(404, {}), isA<NotFoundFailure>());
    expect(AppFailure.fromApiResponse(409, {}), isA<ConflictFailure>());
    expect(AppFailure.fromApiResponse(422, {}), isA<BusinessRuleFailure>());
    expect(AppFailure.fromApiResponse(429, {}), isA<RateLimitedFailure>());
    expect(AppFailure.fromApiResponse(500, 'html'), isA<ServerFailure>());
    expect(AppFailure.fromApiResponse(501, {}), isA<NotAvailableFailure>());
  });

  test('conserve les erreurs de champ et la référence de requête', () {
    final failure = AppFailure.fromApiResponse(400, {
      'code': 'VALIDATION_FAILED',
      'message': 'La requête contient des valeurs invalides.',
      'fieldErrors': {
        'limit': ['Maximum 100.'],
      },
      'requestId': 'req-1',
    });
    expect(failure, isA<ValidationFailure>());
    final validation = failure as ValidationFailure;
    expect(validation.fieldErrors['limit'], ['Maximum 100.']);
    expect(validation.requestId, 'req-1');
    expect(validation.retryable, isFalse);
  });

  test('seules les erreurs transitoires sont réessayables', () {
    expect(const NetworkFailure().retryable, isTrue);
    expect(const RateLimitedFailure().retryable, isTrue);
    expect(const PermissionFailure().retryable, isFalse);
    expect(const ConflictFailure().retryable, isFalse);
  });
}
