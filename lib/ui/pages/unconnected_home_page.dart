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

import 'package:app_links/app_links.dart';
import 'package:libresco/utils/login_link_parser.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:libresco/objects/pojo/account_data.dart';
import 'package:libresco/objects/singletons/account.dart';
import 'package:libresco/objects/singletons/app_config.dart';
import 'package:libresco/objects/singletons/session.dart';
import 'package:libresco/repositories/session_repository.dart';
import 'package:libresco/services/login_service.dart';
import 'package:libresco/ui/components/account_card.dart';
import 'package:libresco/ui/pages/home_page.dart';
import 'package:libresco/ui/pages/loading_page.dart';
import 'package:libresco/ui/pages/qr_code_entry_page.dart';
import 'package:libresco/ui/pages/qr_scan_page.dart';
import 'package:libresco/utils/qr_login_parser.dart';
import 'package:libresco/utils/authentication_in_app_browser.dart';

import '../components/crashlytics_consent_dialog.dart';

class UnconnectedHomePage extends StatefulWidget {
  const UnconnectedHomePage({
    super.key,
  });

  @override
  State<UnconnectedHomePage> createState() => _UnconnectedHomePage();
}

class _UnconnectedHomePage extends State<UnconnectedHomePage> {
  List<AccountData> accounts = List.empty(growable: true);
  late InAppBrowser browser;
  final AppLinks _appLinks = AppLinks();
  StreamSubscription<Uri>? _deepLinkSub;

  final InAppBrowserSettings _browserSettings = InAppBrowserSettings(
    hideToolbarTop: true,
  );
  final InAppWebViewSettings _webViewSettings = InAppWebViewSettings(
    isInspectable: kDebugMode,
    userAgent: AppConfig().userAgent,
    supportZoom: false,
    cacheEnabled: AppConfig().cache,
    useShouldInterceptRequest: true,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showCrashlyticsConsentDialog(context);
    });
    browser = AuthenticationInAppBrowser(context);
    initAccounts();
    _listenDeepLinks();
  }

  void _listenDeepLinks() {
    _appLinks.getInitialLink().then(_handleDeepLink).catchError((Object e) {
      // lien initial illisible : l'app démarre normalement sans deep link
      return false;
    });
    _deepLinkSub = _appLinks.uriLinkStream.listen(_handleDeepLink);
  }

  bool _handleDeepLink(Uri? uri) {
    final idpId = loginIdpIdFromUri(uri);
    if (idpId == null) {
      return false;
    }
    _openCasBrowser(idpId: idpId);
    return true;
  }

  @override
  void dispose() {
    _deepLinkSub?.cancel();
    super.dispose();
  }

  Future<void> initAccounts() async {
    List<Map<String, Object?>> profiles = await SessionRepository.instance.getProfilesList();

    final loadedAccounts = profiles
        .map(
          (p) => AccountData(
            id: p['id'] as int,
            name: (p['name'] ?? '') as String,
            currentEtabName: (p['currentEtabName'] ?? '') as String,
            domain: (p['domain'] ?? '') as String,
            avatarUrl: Account().getBaseUrl() + ((p['picture'] ?? '') as String),
          ),
        )
        .toList();

    setState(() {
      accounts = loadedAccounts;
    });
  }

  void _openCasBrowser({String? idpId}) {
    final loginUrl = '${AppConfig().casBaseURL}/cas/login'
        '?service=${AppConfig().serviceURL}'
        '${idpId != null ? '&idpId=$idpId' : ''}';
    _openUrlInBrowser(loginUrl);
  }

  void _openUrlInBrowser(String url) {
    browser.openUrlRequest(
      urlRequest: URLRequest(
        url: WebUri(url),
      ),
      settings: InAppBrowserClassSettings(
        browserSettings: _browserSettings,
        webViewSettings: _webViewSettings,
      ),
    );
  }

  Future<void> _openAccount(BuildContext context, AccountData account) async {
    bool connected = false;
    Account().setId(account.id);
    Account().setDomain(account.domain);
    await SessionRepository.instance.load();
    connected = await LoginService.instance.hasCASSession();
    if (!connected) {
      Session().clear(persist: true);
      _openCasBrowser();
    } else {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => const LoadingPage(callbackWidget: HomePage()),
        ),
      );
    }
  }

  Future<void> _logoutAccount(
    BuildContext context,
    AccountData accountData,
  ) async {
    await SessionRepository.instance.load(id: accountData.id);
    await LoginService.instance.logout(accountData.domain, false);
    Session().clear();

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Déconnexion du compte ${accountData.name}')),
    );
  }

  Future<void> _deleteAccount(
    BuildContext context,
    AccountData accountData,
  ) async {
    var id = accountData.id;
    await SessionRepository.instance.load(id: id);
    await LoginService.instance.logout(accountData.domain, false);
    await SessionRepository.instance.deleteAll(id: id);

    await initAccounts();

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Suppression du compte ${accountData.name}')),
    );
  }

  void _addAccount() {
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.qr_code_scanner),
              title: const Text('Par QR code'),
              subtitle: const Text('Scanner le QR code de connexion'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                _scanQr();
              },
            ),
            ListTile(
              leading: const Icon(Icons.login),
              title: const Text('Par identifiants'),
              subtitle: const Text('Connexion classique CAS'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                _openCasBrowser();
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _scanQr() async {
    final result = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const QrScanPage()),
    );
    if (result == null || !mounted) return;
    _handleScannedQr(result);
  }

  void _handleScannedQr(String value) {
    final uri = Uri.tryParse(value);
    var handled = false;
    if (uri != null && uri.scheme == 'libresco') {
      handled = _handleDeepLink(uri);
    } else if (uri != null &&
        isQrLoginUrl(
          uri,
          AppConfig().qrValidatorHosts,
          allowInsecureHttp: AppConfig().qrValidatorHostsOverride,
        )) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => QrCodeEntryPage(loginUri: uri),
        ),
      );
      handled = true;
    } else if (uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https')) {
      _openUrlInBrowser(value);
      handled = true;
    }
    if (!handled) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('QR code non reconnu')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                const SizedBox(height: 40),
                AspectRatio(
                  aspectRatio: 1099 / 370,
                  child: Image.asset(
                    'assets/logo.png',
                    width: double.infinity,
                    fit: BoxFit.contain,
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    itemCount: accounts.length,
                    itemBuilder: (context, index) {
                      final account = accounts[index];
                      return AccountCard(
                        title: account.name,
                        subtitle: account.currentEtabName,
                        avatarUrl: account.avatarUrl,
                        onTap: () => _openAccount(context, account),
                        onDelete: () => _deleteAccount(context, account),
                        onLogout: () => _logoutAccount(context, account),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: _addAccount,
                  icon: const Icon(Icons.add),
                  label: const Text('Ajouter un compte'),
                ),
                const SizedBox(height: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
