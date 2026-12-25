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

import 'package:app_settings/app_settings.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:path_provider/path_provider.dart';

import 'package:libresco/ui/components/camera_permission_denied.dart';
import 'package:libresco/utils/login_link_parser.dart';

/// Scanne un QR code et renvoie sa valeur brute via [Navigator.pop].
///
/// Seuls les QR exploitables sont acceptés : deep link `libresco://login`
/// ou URL `http(s)://`. Les autres formats affichent une erreur et le
/// scan continue.
class QrScanPage extends StatefulWidget {
  const QrScanPage({super.key});

  @override
  State<QrScanPage> createState() => _QrScanPageState();
}

class _QrScanPageState extends State<QrScanPage>
    with WidgetsBindingObserver {
  final MobileScannerController _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
  );
  bool _handled = false;
  String? _error;

  bool get _cameraPermissionDenied =>
      _controller.value.error?.errorCode ==
      MobileScannerErrorCode.permissionDenied;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  /// Au retour des réglages (permission éventuellement accordée),
  /// relance le contrôleur : `MobileScanner` ne le fait pas de lui-même
  /// quand la permission était refusée. Le retry est différé d'une frame
  /// et les erreurs absorbées : `start()` jette
  /// `controllerInitializing` si le premier start est encore en vol.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !_cameraPermissionDenied) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_cameraPermissionDenied) return;
      _controller.start().catchError((Object e) {
        debugPrint('QR scan : retry caméra impossible : $e');
      });
    });
  }

  void _retryCameraStart() {
    _controller.start().catchError((Object e) {
      debugPrint('QR scan : démarrage caméra impossible : $e');
    });
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;
    if (capture.barcodes.isEmpty && _error != null) {
      setState(() => _error = null);
      return;
    }
    for (final barcode in capture.barcodes) {
      final value = barcode.rawValue;
      if (value == null || value.isEmpty) continue;
      if (isAcceptedQrValue(value)) {
        _handled = true;
        Navigator.of(context).pop(value);
        return;
      }
      if (_error == null) {
        setState(() {
          _error = 'QR code non reconnu — visez le QR de connexion';
        });
      }
      return;
    }
  }

  /// En debug uniquement : saisie manuelle d'une URL de QR (test sans
  /// caméra, simulateur, QR illisible). Le résultat passe par le même
  /// `_handleScannedQr` que le scan réel.
  Future<void> _enterUrlManually() async {
    final controller = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('URL du QR code'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'https://…'),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              // Le pasteboard et NSUserDefaults du simulateur ne se
              // propagent pas de façon fiable : repli sur un fichier
              // `qrv_debug_url.txt` déposé dans Documents/ du conteneur
              // (accessible depuis le filesystem hôte du Mac).
              try {
                final docs = await getApplicationDocumentsDirectory();
                final file = File('${docs.path}/qrv_debug_url.txt');
                final text = file.existsSync()
                    ? file.readAsStringSync().trim()
                    : '';
                debugPrint('QRV-DEBUG file url: ${text.length} chars');
                if (text.isNotEmpty) {
                  Navigator.of(dialogContext).pop(text);
                }
              } catch (e) {
                debugPrint('QRV-DEBUG file error: $e');
              }
            },
            child: const Text('Coller'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Annuler'),
          ),
          TextButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(controller.text.trim()),
            child: const Text('Valider'),
          ),
        ],
      ),
    );
    if (value == null || value.isEmpty || _handled || !mounted) return;
    _handled = true;
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Scanner un QR code'),
        actions: [
          if (kDebugMode)
            IconButton(
              icon: const Icon(Icons.keyboard),
              tooltip: 'Saisir une URL manuellement (debug)',
              onPressed: _enterUrlManually,
            ),
        ],
      ),
      body: ValueListenableBuilder<MobileScannerState>(
        valueListenable: _controller,
        builder: (context, scannerState, _) {
          if (_cameraPermissionDenied) {
            return CameraPermissionDenied(
              onOpenSettings: () => AppSettings.openAppSettings(),
              onRetry: _retryCameraStart,
              onBack: () => Navigator.of(context).pop(),
            );
          }
          return Stack(
            children: [
              MobileScanner(controller: _controller, onDetect: _onDetect),
              Center(
                child: Container(
                  width: 240,
                  height: 240,
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.white, width: 2),
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
              Positioned(
                left: 24,
                right: 24,
                bottom: 48,
                child: Column(
                  children: [
                    Text(
                      'Placez le QR code de connexion dans le cadre',
                      textAlign: TextAlign.center,
                      style: Theme.of(context)
                          .textTheme
                          .bodyLarge
                          ?.copyWith(color: Colors.white),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.orangeAccent),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
