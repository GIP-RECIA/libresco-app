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

import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:libresco/objects/singletons/account.dart';
import 'package:libresco/objects/singletons/app_config.dart';
import 'package:libresco/objects/singletons/session.dart';
import 'package:libresco/utils/sanitizer.dart';
import 'package:libresco/utils/shared_http_client.dart';
import 'package:logging/logging.dart';

class LoginService {
  final log = Logger('LoginService');

  LoginService._privateConstructor();

  static final LoginService _instance = LoginService._privateConstructor();

  static LoginService get instance => _instance;

  /// Positive session checks are cached for this duration to avoid a
  /// session.json round-trip on every service tap. The cache is keyed on
  /// the cookie value, so a session change invalidates it automatically.
  static const Duration _sessionCacheTtl = Duration(minutes: 5);
  DateTime? _portalSessionValidUntil;
  String? _portalSessionCookieUsed;
  DateTime? _casSessionValidUntil;
  String? _casSessionCookieUsed;

  /// Une entrée de cache est valide si elle n'a pas expiré et si le cookie
  /// courant est celui ayant servi à la valider (non vide).
  static bool _cacheValid(DateTime? validUntil, String? cookieUsed, String currentCookie) {
    return currentCookie.isNotEmpty &&
        validUntil != null &&
        validUntil.isAfter(DateTime.now()) &&
        cookieUsed == currentCookie;
  }

  Future<bool> isAuthorizedByUPortal() async {
    log.fine('Checking ${AppConfig().portalCookieName} validity...');
    if (!await hasPortalSession()) {
      return await instance.unstackedUPortalLogin();
    }
    return true;
  }

  Future<bool> hasPortalSession() async {
    // If user don't have any PortalSessionCookie it is not necessary to make a
    // request, we know we don't have a session
    if (Session().PortalSessionCookie == '') {
      log.finer('No ${AppConfig().portalCookieName} in Session');
      return false;
    }

    final String portalCookie = Session().PortalSessionCookie;
    if (_cacheValid(_portalSessionValidUntil, _portalSessionCookieUsed, portalCookie)) {
      log.finer('Portal session validity served from cache');
      return true;
    }

    final String domain = Account().domain;
    log.finer('Domain for the user is $domain');

    final client = SharedHttpClient.io();
    Uri request = Uri.https(
      domain,
      '/portail/api/session.json',
    );

    log.finer('Making a request to portal : $request');
    log.finer('${AppConfig().portalCookieName}=${sanitize(Session().PortalSessionCookie, visibleCharacters: 3)}');

    final http.Response res = await client
        .get(
          request,
          headers: <String, String>{
            'Cookie': '${AppConfig().portalCookieName}=${Session().PortalSessionCookie}; '
                '${AppConfig().portalIDCookieName}=${Session().IDPortalCookie}',
            'Host': domain
          },
        )
        .timeout(SharedHttpClient.requestTimeout);

    log.finest('Status code : ${res.statusCode}');
    log.finest('Body : ${sanitize(res.body, visibleCharacters: 3)}');
    // If we get a 200 we still need to check if the session is not a guest
    // session
    if (res.statusCode == 200) {
      if (json.decode(res.body)['person']['sessionKey'] != null) {
        log.fine('Portal session is valid !');
        _portalSessionValidUntil = DateTime.now().add(_sessionCacheTtl);
        _portalSessionCookieUsed = portalCookie;
        return true;
      }
      log.fine('Portal session is guest -> Invalid');
      return false;
    }
    // If we have an invalid session this API will return a 404
    else {
      log.fine('Portal session is invalid');
      return false;
    }
  }

  /// Parser - portalSessionCookie & IDPortalCookie
  ({String session, String idportal}) uPortalLoginParser(HttpClientResponse response) {
    String portalSessionCookie = '';
    String idPortalCookie = '';

    List<String>? rawCookiesList = response.headers['set-cookie'];
    if (rawCookiesList != null && rawCookiesList.isNotEmpty) {
      List<String> cookiesList = [];
      for (var rawCookies in rawCookiesList) {
        cookiesList.addAll(rawCookies.split(';'));
      }

      Iterable<String> portalSessionCookieParser = cookiesList.where(
        (str) => str.startsWith(AppConfig().portalCookieName),
      );
      Iterable<String> idPortalCookieParser = cookiesList.where(
        (str) => str.startsWith(AppConfig().portalIDCookieName),
      );
      if (portalSessionCookieParser.isNotEmpty) {
        portalSessionCookie = portalSessionCookieParser.first.substring(
          portalSessionCookieParser.first.indexOf('=') + 1,
        );
        log.finer(
          '${AppConfig().portalCookieName} cookie exists : '
          '${sanitize(portalSessionCookie, visibleCharacters: 3)}',
        );
      } else {
        log.finer('${AppConfig().portalCookieName} cookie not found');
      }
      if (idPortalCookieParser.isNotEmpty) {
        idPortalCookie = idPortalCookieParser.first.substring(idPortalCookieParser.first.indexOf('=') + 1);
        log.finer('idPortal cookie exists : ${sanitize(idPortalCookie, visibleCharacters: 3)}');
      } else {
        log.finer('idPortal cookie not found');
      }
    }

    return (session: portalSessionCookie, idportal: idPortalCookie);
  }

  /// Used to check if the user has a CAS Session
  Future<bool> hasCASSession() async {
    log.finer('Checking if user is connected to CAS');
    if (_cacheValid(_casSessionValidUntil, _casSessionCookieUsed, Session().CASSessionCookie)) {
      log.finer('CAS session validity served from cache');
      return true;
    }
    final client = SharedHttpClient.instance;
    var uri = Uri.https(
      AppConfig().casHost,
      '/cas/login',
    );
    var request = await client.getUrl(uri);
    request.followRedirects = false;
    request.headers.add(
      'Cookie',
      '${AppConfig().casCookieName}=${Session().CASSessionCookie}',
    );

    log.finer('Making this request to CAS server : ${request.uri.toString()}');
    log.finer('Request headers are : ${sanitizeHeaders(request.headers, visibleCharacters: 3)}');

    var response = await request
        .close()
        .timeout(SharedHttpClient.requestTimeout);
    String body = await response
        .transform(utf8.decoder)
        .join()
        .timeout(SharedHttpClient.requestTimeout);

    log.finer('Response status code from cas server : ${response.statusCode}');
    log.finer('Response headers: ${sanitizeHeaders(response.headers, visibleCharacters: 3)}');

    if (body.contains('view-genericsuccess-security')) {
      log.fine('User is connected to CAS');
      _casSessionValidUntil = DateTime.now().add(_sessionCacheTtl);
      _casSessionCookieUsed = Session().CASSessionCookie;
      return true;
    }

    log.fine('User is not connected to CAS');
    return false;
  }

  Future<void> logout(
    String domain,
    bool partial,
  ) async {
    try {
      final client = SharedHttpClient.instance;
      client.userAgent = AppConfig().userAgent;

      log.fine('Logging out the user from CAS');
      Uri casURI = Uri.https(AppConfig().casHost, '/cas/logout');
      if (partial) {
        casURI = Uri.https(
          AppConfig().casHost,
          '/cas/logout',
          {
            'partialLogout': 'true',
          },
        );
      }

      log.finer('Making a request to CAS : $casURI');
      var casRequest = await client.getUrl(casURI);
      casRequest.followRedirects = false;
      casRequest.headers.add(
        'Cookie',
        '${AppConfig().casCookieName}=${Session().CASSessionCookie}',
      );
      log.finer('Request headers are : ${sanitizeHeaders(casRequest.headers, visibleCharacters: 3)}');

      var casResponse = await casRequest
          .close()
          .timeout(SharedHttpClient.requestTimeout);
      log.finer('Response status code from cas server : ${casResponse.statusCode}');
      log.finer('Response headers: ${sanitizeHeaders(casResponse.headers, visibleCharacters: 3)}');

      if (!partial) {
        log.fine('Logging out the user from Portal');
        log.finer('Domain for the user is $domain');
        Uri portalURI = Uri.https(domain, '/portail/Logout');
        log.finer('Making a request to portal : $portalURI');
        log.finer('${AppConfig().portalCookieName}=${sanitize(Session().PortalSessionCookie, visibleCharacters: 3)}');

        var portalRequest = await client.getUrl(portalURI);
        portalRequest.followRedirects = false;
        portalRequest.headers.add(
          'Cookie',
          '${AppConfig().portalCookieName}=${Session().PortalSessionCookie}; '
              '${AppConfig().portalIDCookieName}=${Session().IDPortalCookie}',
        );
        portalRequest.headers.add('Host', domain);

        var portalResponse = await portalRequest
            .close()
            .timeout(SharedHttpClient.requestTimeout);
        log.finer('Response status code from portal : ${portalResponse.statusCode}');
        log.finer('Response headers: ${sanitizeHeaders(portalResponse.headers, visibleCharacters: 3)}');
      }
    } catch (e) {
      log.warning("An error occured while disconnecting an account : $e");
    }
  }

  /// Used to earn the portalSessionCookie
  Future<bool> unstackedUPortalLogin() async {
    // init variables
    int requestCounter = 0;
    String portalSessionCookie = '';
    String idPortalCookie = '';

    /// Request 0 - initial request
    final client = SharedHttpClient.instance;
    var uri = Uri.https(
      AppConfig().casHost,
      '/cas/login',
      {
        'service': '${Account().getBaseUrl()}/portail/Login',
      },
    );
    var request = await client.getUrl(uri);
    request.followRedirects = false;
    request.headers.add(
      'Cookie',
      '${AppConfig().casCookieName}=${Session().CASSessionCookie}',
    );

    log.finer('\nRequest $requestCounter : ${request.uri.toString()}');
    log.finer('request headers : ${sanitizeHeaders(request.headers, visibleCharacters: 3)}');

    // Get the first response
    var response = await request
        .close()
        .timeout(SharedHttpClient.requestTimeout);

    // While we get a redirect
    while (response.isRedirect && requestCounter < 10) {
      // redirect url
      final location = response.headers.value(HttpHeaders.locationHeader);

      if (location != null) {
        uri = uri.resolve(location);

        // If the URI starts with CAS in the first redirect, that means there was a domain change
        // So we remember the domain for the rest of the requests. Once we will obtain userinfos
        // it will not be necessary anymore
        if (requestCounter == 0 && uri.toString().startsWith(AppConfig().casBaseURL)) {
          final service = uri.queryParameters['service'];
          final serviceUri = service == null ? null : Uri.tryParse(service);
          if (serviceUri != null &&
              (serviceUri.scheme == 'http' || serviceUri.scheme == 'https') &&
              serviceUri.host.isNotEmpty) {
            log.fine('Multidomain redirection detected on URL : ${uri.toString()}');
            AppConfig().setUportalBaseURL('${serviceUri.scheme}://${serviceUri.host}');
            log.fine('Base URL for next requests is set to ${serviceUri.scheme}://${serviceUri.host}');
          }
        }

        //Configure the new request
        request = await client.getUrl(uri.resolve(location));
        if (uri.toString().contains(AppConfig().casBaseURL)) {
          request.headers.add(
            'Cookie',
            '${AppConfig().casCookieName}=${Session().CASSessionCookie}',
          );
        }

        /// PARSE portalSessionCookie & idPortal
        log.finer('\nResponse $requestCounter : ${response.statusCode}');
        log.finer('response headers : ${sanitizeHeaders(response.headers, visibleCharacters: 3)}');
        log.finer('response location : $location');

        ({String session, String idportal}) parsingResult = uPortalLoginParser(response);
        if (parsingResult.session != '') {
          portalSessionCookie = parsingResult.session;
        }
        if (parsingResult.idportal != '') {
          idPortalCookie = parsingResult.idportal;
        }

        request.followRedirects = false;

        if (portalSessionCookie != '') {
          request.cookies.add(Cookie(
            AppConfig().portalCookieName,
            portalSessionCookie,
          ));
        }
        if (idPortalCookie != '') {
          request.cookies.add(Cookie(
            AppConfig().portalIDCookieName,
            idPortalCookie,
          ));
        }

        log.finer('\nRequest ${requestCounter + 1} : ${request.uri.toString()}');
        log.finer('request headers : ${sanitizeHeaders(request.headers, visibleCharacters: 3)}');

        requestCounter++;

        response = await request
            .close()
            .timeout(SharedHttpClient.requestTimeout);
      }
    }

    /// Last response
    /// Parse last portalSessionCookie & idPortalCookie
    log.finer('\nResponse $requestCounter : ${response.statusCode}');
    log.finer('response headers : ${sanitizeHeaders(response.headers, visibleCharacters: 3)}');

    ({String session, String idportal}) parsingResult = uPortalLoginParser(response);
    if (parsingResult.session != '') {
      portalSessionCookie = parsingResult.session;
    }
    if (parsingResult.idportal != '') {
      idPortalCookie = parsingResult.idportal;
    }

    log.fine('Final ${AppConfig().portalCookieName} : ${sanitize(portalSessionCookie, visibleCharacters: 3)}');
    log.fine('Final idPortal : ${sanitize(idPortalCookie, visibleCharacters: 3)}');

    if (portalSessionCookie != '') {
      Session().setIDportalCookie(idPortalCookie);
      Session().setPortalSessionCookie(portalSessionCookie);
      Session().persist();
      if (await hasPortalSession()) {
        return true;
      }
    }
    return false;
  }
}
