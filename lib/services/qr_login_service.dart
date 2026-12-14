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

import 'dart:async';
import 'dart:io';

import 'package:libresco/objects/singletons/app_config.dart';
import 'package:libresco/objects/singletons/session.dart';
import 'package:libresco/utils/qr_login_parser.dart';
import 'package:libresco/utils/sanitizer.dart';
import 'package:libresco/utils/shared_http_client.dart';
import 'package:logging/logging.dart';

/// Résultat d'une tentative de connexion par QR code.
enum QrLoginStatus { success, invalidQr, networkError, unexpectedResponse }

/// Échange le code de confirmation QRV contre une session CAS.
///
/// Appelle `<url-qrv>&qr_code=<CODE>` et suit manuellement la chaîne de
/// redirections (QRV → CAS → service) en propageant les cookies entre
/// hôtes. Dès que le cookie TGC du CAS est posé, il est rangé dans
/// [Session] et la chaîne est abandonnée : `unstackedUPortalLogin` la
/// refera depuis une session valide. Aucun retry automatique.
///
/// Le `qr_token` et le `qr_code` ne sont jamais loggés ni persistés.
class QrLoginService {
  final log = Logger('QrLoginService');

  QrLoginService._privateConstructor();

  static final QrLoginService _instance = QrLoginService._privateConstructor();

  static QrLoginService get instance => _instance;

  static const int _maxRedirects = 10;

  /// Cookie jar minimal : host -> (name -> value).
  static void _storeCookies(
    Map<String, Map<String, String>> jar,
    Uri uri,
    HttpClientResponse response,
  ) {
    final rawCookies = response.headers['set-cookie'];
    if (rawCookies == null) return;
    final hostJar = jar.putIfAbsent(uri.host, () => <String, String>{});
    for (final raw in rawCookies) {
      final firstPair = raw.split(';').first;
      final eq = firstPair.indexOf('=');
      if (eq <= 0) continue;
      hostJar[firstPair.substring(0, eq).trim()] =
          firstPair.substring(eq + 1).trim();
    }
  }

  static String? _cookieHeader(Map<String, Map<String, String>> jar, Uri uri) {
    final hostJar = jar[uri.host];
    if (hostJar == null || hostJar.isEmpty) return null;
    return hostJar.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  /// Cherche le cookie CAS dans la réponse et, s'il est posé par l'hôte CAS,
  /// l'enregistre dans [Session]. Renvoie true dans ce cas.
  ///
  /// La comparaison porte sur `authority` (hôte + port) en plus de `host` :
  /// en dev, `casBaseURL` peut inclure un port (`http://localhost:8081`)
  /// alors que `uri.host` ne le contient jamais.
  bool _captureCasCookie(Uri uri, HttpClientResponse response) {
    final casHost = AppConfig().casHost;
    if (uri.host != casHost && uri.authority != casHost) return false;
    final rawCookies = response.headers['set-cookie'];
    if (rawCookies == null) return false;
    for (final raw in rawCookies) {
      final firstPair = raw.split(';').first;
      final eq = firstPair.indexOf('=');
      if (eq <= 0) continue;
      if (firstPair.substring(0, eq).trim() == AppConfig().casCookieName) {
        final value = firstPair.substring(eq + 1).trim();
        log.fine(
          '${AppConfig().casCookieName} reçu : '
          '${sanitize(value, visibleCharacters: 3)}',
        );
        Session().setCASSessionCookie(value);
        Session().persist();
        return true;
      }
    }
    return false;
  }

  /// Soumet [code] sur l'URL QRV [loginUri] et suit la chaîne de
  /// redirections jusqu'au cookie CAS ou à une réponse finale.
  Future<QrLoginStatus> redeemLogin(Uri loginUri, String code) async {
    final jar = <String, Map<String, String>>{};
    var uri = qrLoginUriWithCode(loginUri, code);

    try {
      final client = SharedHttpClient.instance;

      for (var hop = 0; hop <= _maxRedirects; hop++) {
        final request = await client.getUrl(uri);
        request.followRedirects = false;
        final cookieHeader = _cookieHeader(jar, uri);
        if (cookieHeader != null) {
          request.headers.add(HttpHeaders.cookieHeader, cookieHeader);
        }

        log.finer('Request $hop : ${uri.scheme}://${uri.host}${uri.path}');
        final response =
            await request.close().timeout(SharedHttpClient.requestTimeout);

        log.finer('Response $hop : ${response.statusCode}');
        _storeCookies(jar, uri, response);

        if (_captureCasCookie(uri, response)) {
          log.fine('Connexion par QR code réussie');
          return QrLoginStatus.success;
        }

        if (response.isRedirect) {
          final location = response.headers.value(HttpHeaders.locationHeader);
          if (location == null || location.isEmpty) {
            log.warning('Redirect $hop sans en-tête Location');
            return QrLoginStatus.unexpectedResponse;
          }
          uri = uri.resolve(location);
          continue;
        }

        final status = response.statusCode;
        if (status >= 200 && status < 300) {
          if (Session().CASSessionCookie.isNotEmpty) {
            return QrLoginStatus.success;
          }
          log.warning('Réponse $status sans cookie CAS en fin de chaîne');
          return QrLoginStatus.unexpectedResponse;
        }
        if (status == 400 || status == 401 || status == 403 || status == 404) {
          log.fine('QR code refusé par le serveur ($status)');
          return QrLoginStatus.invalidQr;
        }
        if (status >= 500) {
          log.warning('Erreur serveur $status pendant le login QR');
          return QrLoginStatus.networkError;
        }
        log.warning('Statut inattendu $status pendant le login QR');
        return QrLoginStatus.unexpectedResponse;
      }

      log.warning('Chaîne de redirections trop longue (>$_maxRedirects)');
      return QrLoginStatus.unexpectedResponse;
    } on TimeoutException catch (e) {
      log.warning('Timeout pendant le login QR : $e');
      return QrLoginStatus.networkError;
    } on SocketException catch (e) {
      log.warning('Erreur réseau pendant le login QR : $e');
      return QrLoginStatus.networkError;
    } catch (e) {
      log.warning('Erreur inattendue pendant le login QR : $e');
      return QrLoginStatus.networkError;
    }
  }
}
