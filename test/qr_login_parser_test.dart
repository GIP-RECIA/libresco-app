import 'package:libresco/utils/qr_login_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const token =
      'abcdef1234567890ABCDEF1234567890abcdef1234567890ABCDEF1234567890';
  const hosts = {'localhost', 'qrv.recia.fr'};

  Uri validUri() => Uri.parse(
      'https://qrv.recia.fr/cas/login?service=https%3A%2F%2Fent.example.fr%2Flogin&qr_token=$token');

  group('isQrLoginUrl', () {
    test('accepte une URL QRV valide', () {
      expect(isQrLoginUrl(validUri(), hosts), isTrue);
    });

    test('accepte http sur un hôte de dev uniquement', () {
      final uri = Uri.parse(
          'http://localhost/cas/login?service=https%3A%2F%2Fent.example.fr&qr_token=$token');
      expect(isQrLoginUrl(uri, hosts), isTrue);
      final prodHttp = Uri.parse(
          'http://qrv.recia.fr/cas/login?service=https%3A%2F%2Fent.example.fr&qr_token=$token');
      expect(isQrLoginUrl(prodHttp, hosts), isFalse);
    });

    test('refuse un qr_token absent, trop court ou malformé', () {
      expect(
        isQrLoginUrl(
          Uri.parse('https://qrv.recia.fr/cas/login?service=x'),
          hosts,
        ),
        isFalse,
      );
      expect(
        isQrLoginUrl(
          Uri.parse(
              'https://qrv.recia.fr/cas/login?service=x&qr_token=abc123'),
          hosts,
        ),
        isFalse,
      );
      expect(
        isQrLoginUrl(
          Uri.parse(
              'https://qrv.recia.fr/cas/login?service=x&qr_token=${token.replaceAll('a', '-')}'),
          hosts,
        ),
        isFalse,
      );
    });

    test('refuse un service absent ou vide', () {
      expect(
        isQrLoginUrl(
          Uri.parse('https://qrv.recia.fr/cas/login?qr_token=$token'),
          hosts,
        ),
        isFalse,
      );
      expect(
        isQrLoginUrl(
          Uri.parse(
              'https://qrv.recia.fr/cas/login?service=&qr_token=$token'),
          hosts,
        ),
        isFalse,
      );
    });

    test('refuse un chemin sans /cas/login', () {
      expect(
        isQrLoginUrl(
          Uri.parse(
              'https://qrv.recia.fr/autre?service=x&qr_token=$token'),
          hosts,
        ),
        isFalse,
      );
    });

    test('refuse un hôte hors whitelist et une whitelist vide', () {
      final uri = Uri.parse(
          'https://evil.fr/cas/login?service=x&qr_token=$token');
      expect(isQrLoginUrl(uri, hosts), isFalse);
      expect(isQrLoginUrl(validUri(), const {}), isFalse);
    });
  });

  group('qrTokenFromUri', () {
    test('extrait un token valide', () {
      expect(qrTokenFromUri(validUri()), token);
    });

    test('renvoie null si absent ou invalide', () {
      expect(
        qrTokenFromUri(Uri.parse('https://qrv.recia.fr/cas/login')),
        isNull,
      );
      expect(
        qrTokenFromUri(
          Uri.parse('https://qrv.recia.fr/cas/login?qr_token=short'),
        ),
        isNull,
      );
    });
  });

  group('normalizeQrConfirmationCode / isValidQrConfirmationCode', () {
    test('normalise en majuscules sans espaces', () {
      expect(normalizeQrConfirmationCode('  a2b3 '), 'A2B3');
    });

    test('accepte un code de 4 caractères valide', () {
      expect(isValidQrConfirmationCode('A2B3'), isTrue);
      expect(isValidQrConfirmationCode('ZZZ9'), isTrue);
    });

    test('refuse les mauvaises longueurs', () {
      expect(isValidQrConfirmationCode('A2B'), isFalse);
      expect(isValidQrConfirmationCode('A2B3C'), isFalse);
      expect(isValidQrConfirmationCode(''), isFalse);
    });

    test('refuse les caractères ambigus hors alphabet', () {
      for (final c in ['O', '0', 'I', '1', 'L']) {
        expect(isValidQrConfirmationCode('A2${c}3'), isFalse, reason: c);
      }
    });
  });

  group('qrLoginUriWithCode', () {
    test('ajoute qr_code en préservant service et qr_token', () {
      final result = qrLoginUriWithCode(validUri(), 'A2B3');
      expect(result.queryParameters['qr_code'], 'A2B3');
      expect(result.queryParameters['qr_token'], token);
      expect(result.queryParameters['service'],
          'https://ent.example.fr/login');
      expect(result.toString(), contains('qr_code=A2B3'));
    });

    test('remplace un qr_code existant', () {
      final base = Uri.parse(
          'https://qrv.recia.fr/cas/login?service=x&qr_token=$token&qr_code=ZZZZ');
      final result = qrLoginUriWithCode(base, 'A2B3');
      expect(result.queryParameters['qr_code'], 'A2B3');
    });
  });
}
