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

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:libresco/services/qr_login_service.dart';
import 'package:libresco/ui/pages/home_page.dart';
import 'package:libresco/ui/pages/loading_page.dart';
import 'package:libresco/utils/qr_login_parser.dart';
import 'package:logging/logging.dart';

/// Saisie du code de confirmation à 4 caractères affiché à côté du QR code,
/// avec compte à rebours correspondant à la durée de vie du token QRV.
class QrCodeEntryPage extends StatefulWidget {
  final Uri loginUri;

  const QrCodeEntryPage({super.key, required this.loginUri});

  @override
  State<QrCodeEntryPage> createState() => _QrCodeEntryPageState();
}

class _QrCodeEntryPageState extends State<QrCodeEntryPage> {
  final log = Logger('QrCodeEntryPage');

  static const int _initialSeconds = 120;

  final TextEditingController _codeController = TextEditingController();
  Timer? _countdown;
  int _remainingSeconds = _initialSeconds;
  bool _submitting = false;
  String? _errorMessage;

  bool get _expired => _remainingSeconds <= 0;

  @override
  void initState() {
    super.initState();
    _countdown = Timer.periodic(const Duration(seconds: 1), (timer) {
      setState(() {
        _remainingSeconds--;
        if (_remainingSeconds <= 0) {
          timer.cancel();
        }
      });
    });
  }

  @override
  void dispose() {
    _countdown?.cancel();
    _codeController.dispose();
    super.dispose();
  }

  String get _countdownLabel {
    final minutes = (_remainingSeconds ~/ 60).toString().padLeft(2, '0');
    final seconds = (_remainingSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  void _onCodeChanged(String _) {
    if (_errorMessage != null) {
      setState(() => _errorMessage = null);
    } else {
      setState(() {});
    }
  }

  Future<void> _submit() async {
    final code = normalizeQrConfirmationCode(_codeController.text);
    if (!isValidQrConfirmationCode(code) || _submitting || _expired) return;

    setState(() {
      _submitting = true;
      _errorMessage = null;
    });

    final status = await QrLoginService.instance.redeemLogin(
      widget.loginUri,
      code,
    );

    if (!mounted) return;

    switch (status) {
      case QrLoginStatus.success:
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => const LoadingPage(callbackWidget: HomePage()),
          ),
        );
      case QrLoginStatus.invalidQr:
      case QrLoginStatus.unexpectedResponse:
        // Message volontairement générique : l'app ne distingue pas code
        // erroné, token expiré ou token déjà consommé.
        setState(() {
          _submitting = false;
          _errorMessage = 'QRCode invalide ou expiré.';
          _codeController.clear();
        });
      case QrLoginStatus.networkError:
        setState(() {
          _submitting = false;
          _errorMessage =
              'Problème de connexion. Vérifiez votre réseau et réessayez.';
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final canSubmit = !_expired &&
        !_submitting &&
        isValidQrConfirmationCode(
          normalizeQrConfirmationCode(_codeController.text),
        );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Connexion par QR code'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 24),
                const Text(
                  'Saisissez le code à 4 caractères affiché à côté du '
                  'QR code sur votre écran.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                TextField(
                  controller: _codeController,
                  enabled: !_expired && !_submitting,
                  autofocus: true,
                  textAlign: TextAlign.center,
                  textCapitalization: TextCapitalization.characters,
                  autocorrect: false,
                  maxLength: 4,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(
                      RegExp('[a-zA-Z2-9]'),
                    ),
                    UpperCaseTextFormatter(),
                  ],
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    counterText: '',
                    hintText: 'ABCD',
                  ),
                  style: const TextStyle(
                    fontSize: 28,
                    letterSpacing: 8,
                  ),
                  onChanged: _onCodeChanged,
                  onSubmitted: (_) {
                    if (canSubmit) _submit();
                  },
                ),
                const SizedBox(height: 16),
                if (_expired)
                  const Text(
                    'QR code expiré, scannez-le à nouveau',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.red),
                  )
                else
                  Text(
                    _countdownLabel,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                if (_errorMessage != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    _errorMessage!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.red),
                  ),
                ],
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: canSubmit ? _submit : null,
                  child: _submitting
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Valider'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Convertit la saisie en majuscules au fil de la frappe.
class UpperCaseTextFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    return newValue.copyWith(text: newValue.text.toUpperCase());
  }
}
