import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// Jeton aléatoire base64url sans remplissage (RFC 7636 §4.1 : 32 octets donnent 43 caractères).
String randomUrlToken([int bytes = 32]) {
  final random = Random.secure();
  final data = List<int>.generate(bytes, (_) => random.nextInt(256));
  return base64Url.encode(data).replaceAll('=', '');
}

/// Défi PKCE `S256` : base64url(SHA-256(verifier)) sans remplissage.
String codeChallenge(String verifier) =>
    base64Url.encode(sha256.convert(ascii.encode(verifier)).bytes).replaceAll('=', '');
