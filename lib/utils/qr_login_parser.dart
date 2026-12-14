// Copyright (C) 2023 GIP-RECIA, Inc.
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

/// Détection et préparation des URL de connexion par QR code (QRV).
///
/// Le QR affiché par le service embarque une URL
/// `https://<hôte-qrv>/cas/login?service=<url>&qr_token=<token>` : le code de
/// confirmation à 4 caractères n'est jamais dans l'URL, il est saisi par
/// l'utilisateur dans l'application. Fonctions pures, testables hors UI.
library;

/// Alphabet du code de confirmation QRV : sans I, L, O, 0 ni 1 pour éviter
/// les confusions visuelles.
const String _qrCodeAlphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';

final RegExp _qrTokenPattern = RegExp(r'^[a-zA-Z0-9]{64,256}$');

/// Hôtes pour lesquels une URL `http` est tolérée (développement uniquement).
const Set<String> _devHttpHosts = {'localhost', '127.0.0.1'};

bool _isAllowedScheme(Uri uri, Set<String> allowInsecureHttp) {
  if (uri.scheme == 'https') return true;
  return uri.scheme == 'http' &&
      (_devHttpHosts.contains(uri.host) ||
          allowInsecureHttp.contains(uri.host));
}

/// Indique si [uri] est une URL de connexion QRV exploitable :
/// scheme https (http sur hôtes de dev et [allowInsecureHttp] — override
/// de test `QRV_HOSTS` — uniquement), hôte dans [allowedHosts]
/// (fail-closed si la liste est vide), chemin contenant `/cas/login`,
/// paramètres `service` non vide et `qr_token` valide.
bool isQrLoginUrl(
  Uri uri,
  Set<String> allowedHosts, {
  Set<String> allowInsecureHttp = const {},
}) {
  if (allowedHosts.isEmpty) return false;
  if (!_isAllowedScheme(uri, allowInsecureHttp)) return false;
  if (!allowedHosts.contains(uri.host)) return false;
  if (!uri.path.contains('/cas/login')) return false;
  final service = uri.queryParameters['service'];
  if (service == null || service.isEmpty) return false;
  return qrTokenFromUri(uri) != null;
}

/// Extrait le `qr_token` de [uri] s'il est présent et valide
/// (64 à 256 caractères alphanumériques), `null` sinon.
String? qrTokenFromUri(Uri uri) {
  final token = uri.queryParameters['qr_token'];
  if (token == null || !_qrTokenPattern.hasMatch(token)) {
    return null;
  }
  return token;
}

/// Normalise une saisie utilisateur : espaces retirés, majuscules.
String normalizeQrConfirmationCode(String input) {
  return input.trim().toUpperCase();
}

/// Indique si [code] est un code de confirmation valide : exactement
/// 4 caractères de l'alphabet QRV.
bool isValidQrConfirmationCode(String code) {
  if (code.length != 4) return false;
  for (final unit in code.codeUnits) {
    if (!_qrCodeAlphabet.contains(String.fromCharCode(unit))) {
      return false;
    }
  }
  return true;
}

/// Retourne [base] avec le paramètre `qr_code=<code>` ajouté ou remplacé,
/// les autres paramètres étant préservés.
Uri qrLoginUriWithCode(Uri base, String code) {
  final params = Map<String, String>.from(base.queryParameters);
  params['qr_code'] = code;
  return base.replace(
    query: params.entries
        .map((e) =>
            '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}')
        .join('&'),
  );
}
