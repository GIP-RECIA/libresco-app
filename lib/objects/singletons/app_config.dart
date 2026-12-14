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

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';
import 'package:package_info_plus/package_info_plus.dart';

class AppConfig {
  final log = Logger('AppConfig');
  static final AppConfig _instance = AppConfig._internal();

  String? _userAgent;
  String? _casBaseURL = 'https://auth.recia.fr';
  String? _serviceURL = 'https://auth.recia.fr/appMobile';
  String _idpIdQueryParam = 'idpId';
  final String _portalCookieName = 'JSESSIONID';
  final String _portalIDCookieName = 'clusterIDPortail';
  final String _casCookieName = 'TGC';
  final String _cookieDNMAIDName = "dnmaClusterID";
  final String _cookieDNMASessionName = "SESSIONDNMA";
  final String _dnmaDimension = "WEB-PWA";
  String? _uPortalBaseURL = "https://lycees.netocentre.fr";
  final String? _notificationServerUrl = "https://lycees.netocentre.fr/notif-push/token/register";
  String? _staticsPath = '/commun/app-mobile';
  final String _paramEtabContextPath = "/paramuseretab";
  // TODO RECIA : ajouter les hôtes QRV de prod/préprod quand communiqués
  final Set<String> _qrValidatorHosts = {'localhost', '127.0.0.1'};
  final Map<String, String> _externalServices = {
    'PRONOTE': 'pronote://',
  };
  final List<String> _markedFnames = [
    "News",
    "CAPYTALE",
    "ESCO-GLC",
    "MenuCantine",
    "PRONOTE",
  ];
  Map<int, Color> categoryIdToColor = {
    365: Color.fromRGBO(171, 71, 188, 1),
    364: Color.fromRGBO(38, 198, 218, 1),
    363: Color.fromRGBO(255, 172, 47, 1),
    362: Color.fromRGBO(236, 64, 122, 1),
    361: Color.fromRGBO(87, 71, 188, 1),
    360: Color.fromRGBO(102, 187, 106, 1)
  };
  Map<int, String> categoryIdToName = {
    365: "Services RG & Gestion",
    364: "Services Citoyens & Territoriaux",
    363: "Apprentissage & Suivi",
    362: "Administration & Support",
    361: "Communication & Collaboration",
    360: "Documents & Ressources numériques"
  };
  Map<String, String> domainToLogo = {
    "lycees.netocentre.fr": "netocentre-simple.svg",
    "www.chercan.fr": "chercan-simple.svg",
    "www.colleges-eureliens.fr": "collegeseureliens-simple.svg",
    "e-college.indre.fr": "monecollege36-simple.svg",
    "www.touraine-eschool.fr": "touraine-simple.svg",
    "ent.colleges41.fr": "colleges41-simple.svg",
    "mon-e-college.loiret.fr": "monecollege45-simple.svg"
  };
  bool _cache = true;
  final bool loadExternalConfig = false;
  final String configUri = "";

  factory AppConfig() {
    return _instance;
  }

  AppConfig._internal();

  // All the config is loaded from one place :
  // the app does not need to be updated is there is a configuration update
  Future<void> loadConfig() async {
    PackageInfo packageInfo = await PackageInfo.fromPlatform();
    String appName = packageInfo.appName;
    String version = packageInfo.version;
    String plateform = Platform.operatingSystem;
    _userAgent = '$appName/$version ($plateform)';
    log.fine('User agent ${_userAgent!} will be used for requests');

    if (loadExternalConfig) {
      log.finer('Requesting config at $configUri');
      final response = await http.get(
        Uri.parse(configUri),
      );
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        _casBaseURL = data['casBaseURL'];
        _serviceURL = data['serviceURL'];
        _idpIdQueryParam = data['idpIdQueryParam'];
        _uPortalBaseURL = data['uPortalBaseURL'];
        _staticsPath = data['_staticsPath'];
        _cache = data['cache'];
        log.info('Config was successfully loaded : ${toString()}');
      } else {
        throw Exception(
          'Error while loading config, error code is (${response.statusCode})',
        );
      }
    }
  }

  dynamic getAttribute(String name, dynamic value) {
    if (value == null) {
      throw Exception('$name is not defined. Is the configuration loaded ?');
    }
    return value;
  }

  /// Surcharge de configuration pour les tests : `--dart-define=CAS_BASE_URL=…`
  /// et `--dart-define=QRV_HOSTS=hote1,hote2`. Absents en production.
  static const String _casBaseUrlOverride =
      String.fromEnvironment('CAS_BASE_URL');
  static const String _qrValidatorHostsOverride =
      String.fromEnvironment('QRV_HOSTS');

  String get userAgent => getAttribute('_userAgent', _userAgent);

  String get casBaseURL {
    if (_casBaseUrlOverride.isNotEmpty) return _casBaseUrlOverride;
    return getAttribute('_casBaseURL', _casBaseURL);
  }

  String get casHost => casBaseURL.replaceFirst(RegExp(r'^https?://'), '');

  /// Hôte CAS sans port — requis pour les domaines de cookies (RFC 6265).
  String get casHostName => Uri.parse(casBaseURL).host;

  /// Construit une URI vers le CAS en préservant scheme et port de
  /// [casBaseURL]. `Uri.https(casHost, …)` perdrait le port et forcerait https.
  Uri casUri(String path, [Map<String, String>? queryParameters]) {
    final base = casBaseURL.replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$base$path');
    return queryParameters == null
        ? uri
        : uri.replace(queryParameters: queryParameters);
  }

  String get serviceURL => getAttribute('_serviceURL', _serviceURL);

  Map<String, String> get externalServices => getAttribute('_externalServices', _externalServices);

  String get idpIdQueryParam => getAttribute('_idpIdQueryParam', _idpIdQueryParam);

  String get portalCookieName => getAttribute('_portalCookieName', _portalCookieName);

  String get portalIDCookieName => getAttribute('_portalIDCookieName', _portalIDCookieName);

  String get casCookieName => getAttribute('_casCookieName', _casCookieName);

  String get cookieDNMAIDName => getAttribute('_cookieDNMAIDName', _cookieDNMAIDName);

  String get cookieDNMASessionName => getAttribute('_cookieDNMASessionName', _cookieDNMASessionName);

  String get dnmaDimension => getAttribute('_dnmaDimension', _dnmaDimension);

  List<String> get markedFnames => getAttribute('_markedFnames', _markedFnames);

  String get uPortalBaseURL => getAttribute('_uPortalBaseURL', _uPortalBaseURL);

  String get notificationServerUrl => getAttribute('_notificationServerUrl', _notificationServerUrl);

  String get uPortalHost => uPortalBaseURL.replaceFirst(RegExp(r'^https?://'), '');

  void setUportalBaseURL(String value) {
    _uPortalBaseURL = value;
  }

  void setCasBaseURL(String value) {
    _casBaseURL = value;
  }

  String get paramEtabContextPath => getAttribute('_paramEtabContextPath', _paramEtabContextPath);

  /// Hôtes ajoutés via `--dart-define=QRV_HOSTS` : whitelistés pour la
  /// détection QRV et autorisés en http clair (tests locaux uniquement,
  /// jamais renseigné dans les builds de production).
  Set<String> get qrValidatorHostsOverride {
    if (_qrValidatorHostsOverride.isEmpty) return const {};
    return _qrValidatorHostsOverride
        .split(',')
        .map((h) => h.trim())
        .where((h) => h.isNotEmpty)
        .toSet();
  }

  Set<String> get qrValidatorHosts {
    return {..._qrValidatorHosts, ...qrValidatorHostsOverride};
  }

  String get staticsPath => getAttribute('_staticsPath', _staticsPath);

  bool get cache => _cache;

  Color getColorFromCategoryId(int id) {
    if (!categoryIdToName.containsKey(id)) {
      return Colors.grey;
    }
    return categoryIdToColor[id]!;
  }

  String getNameFromCategoryId(int id) {
    if (!categoryIdToName.containsKey(id)) {
      return "";
    }
    return categoryIdToName[id]!;
  }

  String getLogoFromDomain(String domain) {
    if (!domainToLogo.containsKey(domain)) {
      return "netocentre-simple.svg";
    }
    return domainToLogo[domain]!;
  }

  @override
  String toString() {
    return 'AppConfig{'
        '_userAgent: $_userAgent, '
        '_casBaseURL: $_casBaseURL, '
        '_serviceURL: $_serviceURL, '
        '_externalServices: $_externalServices, '
        '_idpIdQueryParam: $_idpIdQueryParam, '
        '_portalCookieName: $_portalCookieName, '
        '_portalIDCookieName: $_portalIDCookieName, '
        '_casCookieName: $_casCookieName, '
        '_cookieDNMAIDName: $_cookieDNMAIDName, '
        '_cookieDNMASessionName: $_cookieDNMASessionName, '
        '_dnmaDimension: $_dnmaDimension, '
        '_markedFnames: $_markedFnames, '
        '_uPortalBaseURL: $_uPortalBaseURL, '
        '_qrValidatorHosts: $_qrValidatorHosts, '
        '_staticsBaseURL: $_staticsPath, '
        '_cache: $_cache'
        '}';
  }
}
