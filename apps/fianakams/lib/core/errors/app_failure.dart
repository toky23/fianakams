/// Erreur présentable à l'utilisateur, en français, sans détail technique.
sealed class AppFailure implements Exception {
  const AppFailure({this.requestId});

  /// Identifiant de requête serveur, à communiquer au support.
  final String? requestId;

  String get title;
  String get message;

  /// Une nouvelle tentative a une chance raisonnable de réussir sans correction.
  bool get retryable => false;

  /// Construit l'erreur correspondant à une réponse `{ code, message, fieldErrors?, requestId }`.
  static AppFailure fromApiResponse(int? statusCode, Object? body) {
    final json = body is Map ? body : const <String, Object?>{};
    final requestId = json['requestId'] is String ? json['requestId'] as String : null;
    final serverMessage = json['message'] is String ? json['message'] as String : null;
    final code = json['code'] is String ? json['code'] as String : null;
    final fieldErrors = <String, List<String>>{};
    if (json['fieldErrors'] is Map) {
      for (final entry in (json['fieldErrors'] as Map).entries) {
        final value = entry.value;
        if (value is List) {
          fieldErrors['${entry.key}'] = value.whereType<String>().toList();
        }
      }
    }
    return switch ((statusCode, code)) {
      (400, _) || (_, 'VALIDATION_FAILED') => ValidationFailure(
        fieldErrors: fieldErrors,
        serverMessage: serverMessage,
        requestId: requestId,
      ),
      (401, _) => SessionFailure(requestId: requestId),
      (403, _) => PermissionFailure(requestId: requestId),
      (404, _) => NotFoundFailure(requestId: requestId),
      (409, _) => ConflictFailure(requestId: requestId),
      (422, _) => BusinessRuleFailure(serverMessage: serverMessage, requestId: requestId),
      (429, _) => RateLimitedFailure(requestId: requestId),
      (501, _) => NotAvailableFailure(
        serverMessage ?? 'Fonction pas encore disponible sur le serveur.',
        requestId: requestId,
      ),
      _ => ServerFailure(requestId: requestId),
    };
  }

  @override
  String toString() => '$runtimeType($message)';
}

class NetworkFailure extends AppFailure {
  const NetworkFailure({super.requestId});
  @override
  String get title => 'Connexion impossible';
  @override
  String get message => 'Le serveur est injoignable. Vérifiez votre connexion puis réessayez.';
  @override
  bool get retryable => true;
}

class SessionFailure extends AppFailure {
  const SessionFailure({super.requestId});
  @override
  String get title => 'Session expirée';
  @override
  String get message => 'Votre session n’est plus valide. Veuillez vous reconnecter.';
}

class PermissionFailure extends AppFailure {
  const PermissionFailure({super.requestId});
  @override
  String get title => 'Accès refusé';
  @override
  String get message => 'Vous n’avez pas les droits nécessaires pour cette action.';
}

class NotFoundFailure extends AppFailure {
  const NotFoundFailure({super.requestId});
  @override
  String get title => 'Introuvable';
  @override
  String get message => 'Cet élément n’existe pas ou ne vous est pas accessible.';
}

class ConflictFailure extends AppFailure {
  const ConflictFailure({super.requestId});
  @override
  String get title => 'Conflit de version';
  @override
  String get message => 'Ces données ont été modifiées entre-temps. Actualisez avant de recommencer.';
}

class ValidationFailure extends AppFailure {
  const ValidationFailure({required this.fieldErrors, this.serverMessage, super.requestId});
  final Map<String, List<String>> fieldErrors;
  final String? serverMessage;
  @override
  String get title => 'Saisie invalide';
  @override
  String get message => serverMessage ?? 'Certaines valeurs sont invalides.';
}

class BusinessRuleFailure extends AppFailure {
  const BusinessRuleFailure({this.serverMessage, super.requestId});
  final String? serverMessage;
  @override
  String get title => 'Opération refusée';
  @override
  String get message => serverMessage ?? 'Cette opération enfreint une règle de gestion.';
}

class RateLimitedFailure extends AppFailure {
  const RateLimitedFailure({super.requestId});
  @override
  String get title => 'Trop de requêtes';
  @override
  String get message => 'Le serveur limite temporairement les requêtes. Réessayez dans un instant.';
  @override
  bool get retryable => true;
}

class ServerFailure extends AppFailure {
  const ServerFailure({super.requestId});
  @override
  String get title => 'Erreur du serveur';
  @override
  String get message => 'Une erreur est survenue côté serveur. Réessayez plus tard.';
  @override
  bool get retryable => true;
}

/// Fonction non réalisée dans ce mode ou à cette étape du projet.
class NotAvailableFailure extends AppFailure {
  const NotAvailableFailure(this.detail, {super.requestId});
  final String detail;
  @override
  String get title => 'Pas encore disponible';
  @override
  String get message => detail;
}

class UnexpectedFailure extends AppFailure {
  const UnexpectedFailure();
  @override
  String get title => 'Erreur inattendue';
  @override
  String get message => 'Une erreur inattendue est survenue.';
  @override
  bool get retryable => true;
}

AppFailure asAppFailure(Object error) => error is AppFailure ? error : const UnexpectedFailure();
