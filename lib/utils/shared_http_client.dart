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

import 'dart:io';

import 'package:http/io_client.dart';

import 'package:libresco/objects/singletons/app_config.dart';

/// Shared [HttpClient] for all portal/CAS/DNMA calls.
///
/// Reusing a single client enables TCP/TLS connection reuse (keep-alive)
/// instead of paying a full handshake for every request, and centralizes
/// connection/idle timeouts.
class SharedHttpClient {
  SharedHttpClient._();

  /// Upper bound for a single request/response exchange.
  static const Duration requestTimeout = Duration(seconds: 30);

  static final HttpClient instance = _create();

  static HttpClient _create() {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 10);
    client.idleTimeout = const Duration(seconds: 20);
    client.userAgent = AppConfig().userAgent;
    return client;
  }

  /// Fresh [IOClient] wrapper around the shared client (cheap to create,
  /// shares the underlying connection pool).
  static IOClient io() => IOClient(instance);
}
