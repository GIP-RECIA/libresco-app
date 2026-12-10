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

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:libresco/objects/enums/user_info_loading_state.dart';
import 'package:libresco/objects/singletons/app_config.dart';
import 'package:libresco/objects/singletons/session.dart';
import 'package:libresco/objects/singletons/user_info.dart';
import 'package:libresco/repositories/session_repository.dart';
import 'package:libresco/services/dnma_service.dart';
import 'package:libresco/services/login_service.dart';
import 'package:libresco/services/portal_service.dart';
import 'package:libresco/ui/pages/unconnected_home_page.dart';
import 'package:libresco/utils/sanitizer.dart';
import 'package:libresco/utils/shared_http_client.dart';
import 'package:logging/logging.dart';

import '../../objects/singletons/account.dart';
import 'home_page.dart';

class LoadingPage extends StatefulWidget {
  final Widget callbackWidget;

  const LoadingPage({
    required this.callbackWidget,
    super.key,
  });

  @override
  State<StatefulWidget> createState() => _LoadingPage();
}

class _LoadingPage extends State<LoadingPage> {
  @override
  void initState() {
    super.initState();
    LoadingPageUtils(context, widget.callbackWidget).loadDataFromAPI();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(
              width: MediaQuery.of(context).size.width * 0.9,
              child: const LinearProgressIndicator(),
            ),
            const SizedBox(height: 30),
            Text(
              'Récupération des données en cours.\nVeuillez Patienter.',
              textAlign: TextAlign.center,
              style: GoogleFonts.nunito(
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class LoadingPageUtils {
  final log = Logger('LoadingPageUtils');

  BuildContext context;
  Widget callbackWidget;

  LoadingPageUtils(
    this.context,
    this.callbackWidget,
  );

  Future<String> obtainServiceTicket() async {
    log.fine('Obtaining service ticket from CAS');
    final client = SharedHttpClient.instance;
    var uri = Uri.https(
      AppConfig().casHost,
      '/cas/login',
      {"service": AppConfig().serviceURL},
    );
    var request = await client.getUrl(uri);
    request.followRedirects = false;
    request.headers.add(
      'Cookie',
      '${AppConfig().casCookieName}=${Session().CASSessionCookie}',
    );
    log.finest('Making this request to CAS server : ${request.uri.toString()}');
    log.finest('Request headers are : ${sanitizeHeaders(request.headers, visibleCharacters: 3)}');
    var response = await request
        .close()
        .timeout(SharedHttpClient.requestTimeout);
    log.finest('Response status code from cas server : ${response.statusCode}');
    log.finest('Response headers: ${sanitizeHeaders(response.headers, visibleCharacters: 3)}');
    final String? location = response.headers.value(HttpHeaders.locationHeader);
    if (location == null || !location.contains('ticket=')) {
      log.warning(
        'No service ticket in CAS response (status ${response.statusCode})',
      );
      return '';
    }
    final String st = location.split('ticket=').last;
    log.finer('Service ticket extracted from headers is : ${sanitize(st, visibleCharacters: 3)}');
    return st;
  }

  Future<void> sendTokenToServer(String token) async {
    String serviceTicket = await obtainServiceTicket();
    if (serviceTicket.isEmpty) {
      log.warning('No service ticket obtained, token will not be sent');
      return;
    }
    final String url = AppConfig().notificationServerUrl;
    final String uid = UserInfo().uid;
    log.info(
      "Sending FCM Token ${sanitize(token, visibleCharacters: 3)} to $url for ${sanitize(uid, visibleCharacters: 3)}",
    );
    await http.post(
      Uri.parse(url),
      headers: {
        "Content-Type": "application/json",
      },
      body: jsonEncode({
        "ticket": serviceTicket,
        "token": token,
      }),
    );
  }

  Future<void> initFCM() async {
    if (Firebase.apps.isEmpty) {
      log.warning('Firebase is not initialized, FCM setup skipped');
      return;
    }
    try {
      FirebaseMessaging messaging = FirebaseMessaging.instance;
      await messaging.requestPermission();
      String? token = await messaging.getToken();
      if (token != null) {
        await sendTokenToServer(token);
      }
      // Send new token if it changes
      FirebaseMessaging.instance.onTokenRefresh.listen((newToken) {
        sendTokenToServer(newToken);
      });
    } catch (e) {
      log.warning('FCM initialization failed : $e');
    }
  }

  Future<void> loadDataFromAPI() async {
    log.info('Loading data from portal API...');
    // Try to login to portal once : if we get a user we're connected
    if (!await LoginService.instance.hasPortalSession()) {
      // If we get a guest user, try again (if the CAS session is still valid)
      log.info('Portal session is invalid');
      await LoginService.instance.unstackedUPortalLogin();
      if (!await LoginService.instance.hasPortalSession()) {
        // If we get a guest user again, that means CAS session is not valid,
        // and we need to redo the login phase
        log.info('CAS session is invalid');
        Session().clear(persist: true);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(
              builder: (context) => const UnconnectedHomePage(),
            ),
          );
        });
        return;
      } else {
        log.info('Restored portal session by creating a new one');
      }
    } else {
      log.info('Portal session is valid');
    }

    // Once we are sure to be connected, we can request the infos from the
    // portal APIs
    UserInfoLoadingState loadingState = await PortalService.instance.loadUserInfo();
    if (loadingState == UserInfoLoadingState.success) {
      log.info('Data was loaded successfully, now exiting loading page...');
      final String uid = UserInfo().uid;
      // Independent post-login tasks run in parallel instead of serially
      await Future.wait([
        _persistAccountCleanup(uid),
        _safeAsync(
          DnmaService.instance.mark(
            AppConfig().dnmaDimension,
            "Portail",
            "https://${Account().domain}/portail/f/accueil/normal/render.uP",
          ),
          'DNMA mark',
        ),
        // Once we are logged in we send our token to the notification server
        _safeAsync(initFCM(), 'FCM init'),
      ]);
      navigatorPush();
    } else if (loadingState == UserInfoLoadingState.refresh) {
      // We need to wait a little bit to make sur partial logout is finished
      Future.delayed(const Duration(seconds: 1), () {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => const LoadingPage(callbackWidget: HomePage()),
          ),
        );
      });
    } else {
      log.shout('Error during loading');
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (context) => const UnconnectedHomePage(),
        ),
      );
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Une erreur est survenue lors de la récupération des données du compte.'
            '\n Veuillez réessayer ultérieurement.',
          ),
          duration: Duration(seconds: 10),
        ),
      );
    }
  }

  Future<void> _persistAccountCleanup(String uid) async {
    final bool exists = await SessionRepository.instance.doesAccountAlreadyExists(uid);
    if (exists) {
      log.warning(
        "An account with uid ${sanitize(uid, visibleCharacters: 3)} already exists ! Cleaning the initial account...",
      );
      await SessionRepository.instance.deleteExistingProfile(
        uid,
        Account().id!,
      );
    }
  }

  Future<void> _safeAsync(Future<void> future, String what) async {
    try {
      await future;
    } catch (e) {
      log.warning('$what failed : $e');
    }
  }

  void navigatorPush() {
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (context) => callbackWidget),
    );
  }
}
