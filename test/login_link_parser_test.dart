import 'package:libresco/utils/login_link_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('loginIdpIdFromUri', () {
    test('accepte un deep link valide', () {
      expect(
        loginIdpIdFromUri(Uri.parse('libresco://login?idpId=autres-publics')),
        'autres-publics',
      );
    });

    test('accepte les caractères alphanumériques, tirets et underscores', () {
      expect(
        loginIdpIdFromUri(Uri.parse('libresco://login?idpId=Idp_2-test')),
        'Idp_2-test',
      );
    });

    test('rejette un URI null', () {
      expect(loginIdpIdFromUri(null), isNull);
    });

    test('rejette un mauvais scheme', () {
      expect(
        loginIdpIdFromUri(Uri.parse('https://login?idpId=autres-publics')),
        isNull,
      );
    });

    test('rejette un mauvais host', () {
      expect(
        loginIdpIdFromUri(Uri.parse('libresco://evil?idpId=autres-publics')),
        isNull,
      );
    });

    test('rejette un idpId absent', () {
      expect(loginIdpIdFromUri(Uri.parse('libresco://login')), isNull);
    });

    test('rejette un idpId vide', () {
      expect(loginIdpIdFromUri(Uri.parse('libresco://login?idpId=')), isNull);
    });

    test('rejette un idpId avec injection de caractères spéciaux', () {
      for (final malicious in [
        'a b', 'a&b', 'a=b', 'a/b', 'a%20b', 'a?b', 'a#b', 'a.b', '../x',
        'a\$b', 'a@b',
      ]) {
        final uri = Uri.parse(
            'libresco://login?idpId=${Uri.encodeQueryComponent(malicious)}');
        expect(loginIdpIdFromUri(uri), isNull, reason: 'devrait rejeter « $malicious »');
      }
    });

    test('rejette un idpId trop long ou unicode', () {
      expect(
        loginIdpIdFromUri(Uri.parse('libresco://login?idpId=café')),
        isNull,
      );
    });
  });

  group('isAcceptedQrValue', () {
    test('accepte le deep link de connexion', () {
      expect(isAcceptedQrValue('libresco://login?idpId=autres-publics'), isTrue);
    });

    test('accepte les URL http et https', () {
      expect(isAcceptedQrValue('https://auth.recia.fr/cas/login'), isTrue);
      expect(isAcceptedQrValue('http://example.com'), isTrue);
    });

    test('rejette les chaînes vides ou non-URI', () {
      expect(isAcceptedQrValue(''), isFalse);
      expect(isAcceptedQrValue('bonjour'), isFalse);
      expect(isAcceptedQrValue('1234567890'), isFalse);
    });

    test('rejette les schemes dangereux', () {
      expect(isAcceptedQrValue('javascript:alert(1)'), isFalse);
      expect(isAcceptedQrValue('file:///etc/passwd'), isFalse);
      expect(isAcceptedQrValue('data:text/html,<script>'), isFalse);
    });

    test('rejette un deep link libresco invalide', () {
      expect(isAcceptedQrValue('libresco://login'), isFalse);
      expect(isAcceptedQrValue('libresco://autre?idpId=x'), isFalse);
      expect(isAcceptedQrValue('libresco://login?idpId=a b'), isFalse);
    });

    test('rejette les contenus type wifi ou contact', () {
      expect(isAcceptedQrValue('WIFI:S:Box;T:WPA;P:mdp;;'), isFalse);
      expect(isAcceptedQrValue('BEGIN:VCARD'), isFalse);
      expect(isAcceptedQrValue('mailto:a@b.fr'), isFalse);
      expect(isAcceptedQrValue('tel:+33600000000'), isFalse);
    });
  });
}
