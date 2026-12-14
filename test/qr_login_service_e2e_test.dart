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

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:libresco/objects/singletons/app_config.dart';
import 'package:libresco/objects/singletons/session.dart';
import 'package:libresco/services/qr_login_service.dart';
import 'package:libresco/utils/qr_login_parser.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Test E2E de la redemption QR : vrai QRV sur localhost + mock du CAS
/// principal (seul morceau appartenant à RECIA).
///
/// Le mock joue le rôle du CAS : il reçoit `service?ticket=ST-…`, valide
/// le ticket auprès du vrai QRV (`/cas/serviceValidate`), pose un cookie
/// TGC et redirige vers un service final.
///
/// Prérequis : QRV lancé sur localhost:8081 avec
///   QRV_CLIENT_ID=mce-client QRV_CLIENT_SECRET=s3cret
///   QRV_SERVICES_WHITELIST=http://127.0.0.1:18099/cas/login,…
const String _qrvBase = 'http://localhost:8081';
const String _mockBase = 'http://127.0.0.1:18099';
final String _basicAuth =
    'Basic ${base64Encode(utf8.encode('mce-client:s3cret'))}';
const String _mockTgc = 'e2e-tgc-abc123';

void main() {
  late HttpServer mockCas;

  setUpAll(() async {
    PackageInfo.setMockInitialValues(
      appName: 'libresco',
      version: '0.0.1',
      buildNumber: '1',
      buildSignature: 'e2e',
      packageName: 'com.techflare.libresco',
    );
    await AppConfig().loadConfig();
    AppConfig().setCasBaseURL(_mockBase);
    mockCas = await HttpServer.bind(InternetAddress.loopbackIPv4, 18099);
    mockCas.listen(_handleMockCas);
  });

  tearDownAll(() async {
    await mockCas.close(force: true);
  });

  setUp(() {
    Session().clear();
  });

  Future<({String token, String code})> generate({String uid = 'jdupont'}) async {
    final res = await http.post(
      Uri.parse('$_qrvBase/api/generate'),
      headers: {
        'Authorization': _basicAuth,
        'Content-Type': 'application/json',
      },
      body: jsonEncode({'uid': uid}),
    );
    expect(res.statusCode, 200, reason: 'generate a échoué : ${res.body}');
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    return (token: data['token'] as String, code: data['code'] as String);
  }

  Uri loginUriFor(String token, {String service = '$_mockBase/cas/login'}) {
    final encoded = Uri.encodeQueryComponent(service);
    return Uri.parse(
      '$_qrvBase/cas/login?service=$encoded&qr_token=$token',
    );
  }

  test('login nominal : QRV → CAS mock → TGC capturé', () async {
    final qr = await generate();
    final uri = loginUriFor(qr.token);
    expect(isQrLoginUrl(uri, AppConfig().qrValidatorHosts), isTrue);

    final status = await QrLoginService.instance.redeemLogin(uri, qr.code);

    expect(status, QrLoginStatus.success);
    expect(Session().CASSessionCookie, _mockTgc);
  });

  test('code erroné puis code correct : tentative comptée, retry possible',
      () async {
    final qr = await generate();
    final uri = loginUriFor(qr.token);
    final wrongCode = qr.code == 'AAAA' ? 'BBBB' : 'AAAA';

    final first =
        await QrLoginService.instance.redeemLogin(uri, wrongCode);
    expect(first, QrLoginStatus.invalidQr);
    expect(Session().CASSessionCookie, isEmpty);

    final second = await QrLoginService.instance.redeemLogin(uri, qr.code);
    expect(second, QrLoginStatus.success);
    expect(Session().CASSessionCookie, _mockTgc);
  });

  test('rejeu : le même token consommé est refusé', () async {
    final qr = await generate();
    final uri = loginUriFor(qr.token);

    expect(
      await QrLoginService.instance.redeemLogin(uri, qr.code),
      QrLoginStatus.success,
    );

    Session().clear();
    final replay = await QrLoginService.instance.redeemLogin(uri, qr.code);
    expect(replay, QrLoginStatus.invalidQr);
  });

  test('service hors whitelist : rejet sans brûler le token', () async {
    final qr = await generate();
    final badUri = loginUriFor(
      qr.token,
      service: 'https://evil.example.com/callback',
    );

    final rejected =
        await QrLoginService.instance.redeemLogin(badUri, qr.code);
    expect(rejected, QrLoginStatus.invalidQr);

    // Le token n'a pas été consommé : le bon service passe ensuite.
    final goodUri = loginUriFor(qr.token);
    final status = await QrLoginService.instance.redeemLogin(goodUri, qr.code);
    expect(status, QrLoginStatus.success);
  });
}

/// Endpoint de délégation CAS mocké : `GET /cas/login?ticket=ST-…`.
/// Valide le ticket auprès du vrai QRV puis pose le TGC et redirige.
Future<void> _handleMockCas(HttpRequest req) async {
  final path = req.uri.path;
  if (path == '/cas/login' && req.uri.queryParameters.containsKey('ticket')) {
    final ticket = req.uri.queryParameters['ticket']!;
    // Le protocole CAS exige le paramètre service, identique à celui de
    // l'URL QR : c'est l'endpoint de délégation lui-même.
    final service = Uri.encodeQueryComponent('$_mockBase/cas/login');
    final http.Response validation;
    try {
      validation = await http
          .get(
            Uri.parse(
              '$_qrvBase/cas/serviceValidate?ticket=${Uri.encodeQueryComponent(ticket)}&service=$service',
            ),
          )
          .timeout(const Duration(seconds: 10));
    } catch (_) {
      req.response.statusCode = HttpStatus.badGateway;
      await req.response.close();
      return;
    }
    if (validation.body.contains('authenticationSuccess')) {
      req.response.statusCode = HttpStatus.found;
      req.response.headers.set('location', '/final?ticket=ST-E2E');
      req.response.headers.add(
        'set-cookie',
        'TGC=$_mockTgc; Path=/; HttpOnly',
      );
      await req.response.close();
      return;
    }
    req.response.statusCode = HttpStatus.unauthorized;
    await req.response.close();
    return;
  }
  if (path == '/final') {
    req.response.statusCode = HttpStatus.ok;
    req.response.write('welcome');
    await req.response.close();
    return;
  }
  req.response.statusCode = HttpStatus.notFound;
  await req.response.close();
}
