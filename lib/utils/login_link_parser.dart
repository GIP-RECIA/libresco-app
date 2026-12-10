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

/// Extraction et validation des liens de connexion (deep links et contenus
/// de QR codes). Fonctions pures pour rester testables hors UI.
library;

final RegExp _idpIdPattern = RegExp(r'^[a-zA-Z0-9_-]+$');

/// Renvoie l'`idpId` d'un deep link `libresco://login?idpId=<guichet>`,
/// ou `null` si l'URI n'est pas un deep link de connexion valide.
String? loginIdpIdFromUri(Uri? uri) {
  if (uri == null || uri.scheme != 'libresco' || uri.host != 'login') {
    return null;
  }
  final idpId = uri.queryParameters['idpId'];
  if (idpId == null || !_idpIdPattern.hasMatch(idpId)) {
    return null;
  }
  return idpId;
}

/// Indique si une valeur scannée est exploitable pour la connexion :
/// deep link `libresco://login` valide ou URL `http(s)://`.
bool isAcceptedQrValue(String value) {
  if (value.isEmpty) return false;
  final uri = Uri.tryParse(value);
  if (uri == null) return false;
  if (loginIdpIdFromUri(uri) != null) return true;
  return uri.scheme == 'http' || uri.scheme == 'https';
}
