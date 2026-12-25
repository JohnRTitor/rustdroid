import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/features/terminal/models/ssh_target.dart';

void main() {
  group('SshTarget', () {
    test('equal targets are equal and share their hash', () {
      const SshTarget first = SshTarget(
        host: 'example.com',
        port: 2222,
        username: 'dev',
      );
      const SshTarget second = SshTarget(
        host: 'example.com',
        port: 2222,
        username: 'dev',
      );

      expect(first, second);
      expect(first.hashCode, second.hashCode);
      expect(first.label, 'dev@example.com');
    });

    test('every field is part of the identity', () {
      const SshTarget base = SshTarget(host: 'example.com', username: 'dev');
      expect(base, isNot(const SshTarget(host: 'other.com', username: 'dev')));
      expect(
        base,
        isNot(
          const SshTarget(host: 'example.com', port: 2222, username: 'dev'),
        ),
      );
      expect(
        base,
        isNot(const SshTarget(host: 'example.com', username: 'other')),
      );
      expect(
        base,
        isNot(
          const SshTarget(
            host: 'example.com',
            username: 'dev',
            authMethod: SshAuthMethod.privateKey,
          ),
        ),
      );
      expect(
        base,
        isNot(
          const SshTarget(
            host: 'example.com',
            username: 'dev',
            privateKeyPath: '/keys/id',
          ),
        ),
      );
    });
  });
}
