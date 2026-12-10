# Libresco

Application mobile **Flutter** (package `libresco`, version `0.0.1+3`) éditée
par le **GIP-RECIA** pour les usagers des portails éducatifs de la région
**Centre-Val de Loire**.

Libresco est un **POC** (Proof of Concept) qui combine le frontend et le
backend de POCs antérieurs. Il s'agit d'un portail étudiant mobile qui :

- s'authentifie via le **SSO CAS** (`https://auth.recia.fr`) dans une webview
  in-app, puis établit une session **uPortal** par échanges HTTP directs ;
- propose deux entrées de connexion : **par identifiants** (webview CAS
  classique) et **par scan de QR code** (lecteur intégré, voir plus bas) ;
- affiche une page d'accueil distante et une grille de services (portlets)
  issus du portail académique de l'usager ;
- ouvre les services dans des webviews pré-authentifiées par injection de
  cookies de session ;
- gère le **multi-comptes** (profils persistés dans une base **SQLCipher**
  chiffrée) et le **multi-établissements** (bascule de domaine via le CAS) ;
- reçoit des notifications push via **Firebase Cloud Messaging** (optionnel,
  désactivé par défaut — voir plus bas).

Identifiants de packaging : `fr.recia.ent.libresco.libresco` (Android
`applicationId` et iOS `PRODUCT_BUNDLE_IDENTIFIER`).

## Stack

- **Flutter / Dart** — contrainte SDK `>=3.4.1 <4.0.0` (`pubspec.yaml`).
  Aucun fichier ne fige la version Flutter : l'environnement local utilise
  Flutter 3.47.7 stable / Dart 3.13.5. `.nvmrc` (Node 24) et `.sdkmanrc`
  (Java 17) ne concernent que l'outillage JS (yarn/husky, commitlint), pas le
  build Flutter.
- **Packages clés** : `flutter_inappwebview` (webviews + login CAS),
  `http`, `sqflite_sqlcipher` + `flutter_secure_storage` (persistance
  chiffrée), `firebase_core` / `firebase_messaging` / `firebase_crashlytics`,
  `flutter_local_notifications`, `url_launcher`, `google_fonts`,
  `flutter_svg`, `mobile_scanner` (lecteur QR), `app_links` (deep links).
- **Pas de framework de state management** : état global par singletons
  mutables (`Session`, `Account`, `UserInfo`, `Services`, `AppConfig`) +
  `setState`/`ChangeNotifier` minimal.

## Documentation

| Document | Sujet |
|---|---|
| [`docs/Authentication.md`](docs/Authentication.md) | Flux d'authentification et persistance des cookies de session |
| [`docs/Portal-API.md`](docs/Portal-API.md) | Endpoints du portail (portlets, favoris, userinfo) |
| [`docs/Test.md`](docs/Test.md) | Tests unitaires et d'intégration |
| [`docs/Icons.md`](docs/Icons.md) | Génération splash screen et icônes de lancement |
| [`docs/LoadingPage.md`](docs/LoadingPage.md) | Page de chargement (stub, TODO) |

> **Attention** : ces documents historiques sont **partiellement obsolètes**
> par rapport au code actuel. Exemples vérifiés : `Authentication.md`
> décrit `TokenRepository`/`TokenManager` qui n'existent plus (remplacés par
> `Session`/`SessionRepository`/`UserInfoRepository`) et un callback
> `onLoadStart` là où le code utilise `onLoadStop` ; `Portal-API.md`
> mentionne un singleton `Service` là où le code utilise `Services` ;
> `Test.md` décrit une suite Patrol/`integration_test` absente du repo ;
> `LoadingPage.md` est un TODO. En cas de doute, faire foi au code.

## Connexion — les deux entrées

### 1. Par identifiants

« Ajouter un compte » → « Par identifiants » ouvre la webview CAS
(`${casBaseURL}/cas/login?service=…`). Le login se fait dans la webview ; le
ticket de session (TGC) naît dans le cookie store de l'app, ce qui permet
d'établir ensuite la session uPortal par appels HTTP directs
(`lib/services/login_service.dart`).

### 2. Par scan de QR code

« Ajouter un compte » → « Par QR code » ouvre le lecteur intégré
(`lib/ui/pages/qr_scan_page.dart`, basé sur `mobile_scanner`). Deux formats
sont acceptés :

- `libresco://login?idpId=<guichet>` — ouvre la webview CAS
  pré-sélectionnée sur le guichet demandé. L'`idpId` est validé
  (`^[a-zA-Z0-9_-]+$`) avant ouverture ;
- toute URL `http(s)://` — ouverte directement dans la webview
  d'authentification.

Tout autre contenu affiche « QR code non reconnu » et le scan continue.
Permissions requises : `NSCameraUsageDescription` (iOS) et `CAMERA`
(Android).

Ce premier format est le même schéma que le deep link déclaré dans
`AndroidManifest.xml` et `Info.plist` — un QR scanné avec le lecteur intégré
et un lien `libresco://` ouvert depuis l'extérieur aboutissent au même
traitement. Génération d'un QR de test :

```bash
dart run tool/generate_qr.dart 'libresco://login?idpId=<guichet>' qr.svg
```

## Build & exécution

Prérequis : Flutter stable compatible avec le SDK Dart `>=3.4.1 <4.0.0`
(l'environnement de développement utilise Flutter 3.47.7 / Dart 3.13.5).

```bash
flutter pub get
flutter run            # cible par défaut (simulateur/émulateur)
flutter run -d <id>    # cible un appareil précis (flutter devices)
```

### Firebase — désactivé par défaut

L'initialisation Firebase (`Firebase.initializeApp`, Crashlytics,
`initNotifications`) est conditionnée au flag de compilation
(`lib/main.dart`) :

```bash
flutter run --dart-define ENABLE_FIREBASE=true
```

Sans ce flag, l'app fonctionne sans Firebase (pas de push ni de
Crashlytics).

> **Attention, fichiers gitignorés** : `lib/firebase_options.dart`,
> `ios/Runner/GoogleService-Info.plist`, `android/app/google-services.json`
> et `firebase.json` sont exclus de Git (`.gitignore`). Or
> `lib/main.dart` importe `firebase_options.dart`
> **inconditionnellement** : un checkout frais ne compile pas sans ce
> fichier. Les valeurs actuellement présentes sont des valeurs factices de
> développement (`libresco-demo-local`). Le fichier
> `android/app/google-services.json` est de toute façon absent : le build
> release Android avec le plugin `com.google.gms.google-services` exige le
> vrai fichier.

### Remarques

- `pubspec.yaml` contient un `dependency_overrides` (`sqflite_common: 2.5.4`)
  obligatoire pour `sqflite_sqlcipher`.
- `shared_preferences`, `webview_flutter` et `mocktail` sont déclarés dans
  `pubspec.yaml` mais **jamais importés** dans `lib/` ni `test/`.
- `version:` = `0.0.1+3` ; `publish_to: 'none'` (package privé).
- Licence Apache 2.0, copyright `GIP-RECIA, Inc.`.
