import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dice_next_app/api/cookie_jar.dart';

void main() {
  group('PersistentCookieJar', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('splits comma-joined Set-Cookie headers while preserving Expires date',
        () {
      const raw =
          'dn_session_1=abc123; Path=/; Expires=Wed, 21 Oct 2036 07:28:00 GMT; HttpOnly, '
          'dn_pref=dark; Path=/; Max-Age=3600';
      final parts = PersistentCookieJar.splitSetCookieHeader(raw);
      expect(parts, hasLength(2));
      expect(parts[0], contains('dn_session_1=abc123'));
      expect(parts[0], contains('Wed, 21 Oct 2036'));
      expect(parts[1], contains('dn_pref=dark'));
    });

    test('persists per-origin session cookies across reloads', () async {
      final prefs = await SharedPreferences.getInstance();
      final jar1 = PersistentCookieJar(prefs: prefs);
      final uriA = Uri.parse('http://127.0.0.1:18088/api/auth/login');
      final uriB = Uri.parse('http://127.0.0.1:19000/api/auth/login');

      await jar1.saveFromResponse(
        uriA,
        'dn_session_inst1=secret-token; Path=/; Max-Age=86400; HttpOnly',
      );
      expect(jar1.cookieHeaderFor(uriA), 'dn_session_inst1=secret-token');
      expect(jar1.cookieHeaderFor(uriB), isNull);

      final jar2 = PersistentCookieJar();
      await jar2.load(prefs);
      expect(jar2.cookieHeaderFor(uriA), 'dn_session_inst1=secret-token');
      expect(jar2.cookieHeaderFor(uriB), isNull);
    });

    test('removes cookie on Max-Age=0 (logout)', () async {
      final prefs = await SharedPreferences.getInstance();
      final jar = PersistentCookieJar(prefs: prefs);
      final uri = Uri.parse('http://127.0.0.1:18088/api/auth/logout');

      await jar.saveFromResponse(
        uri,
        'dn_session_inst1=tok; Path=/; Max-Age=3600',
      );
      expect(jar.cookieHeaderFor(uri), 'dn_session_inst1=tok');

      await jar.saveFromResponse(
        uri,
        'dn_session_inst1=; Path=/; Max-Age=0',
      );
      expect(jar.cookieHeaderFor(uri), isNull);
    });
  });
}
