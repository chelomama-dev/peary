import 'package:flutter_test/flutter_test.dart';
import 'package:peary/features/invitations/data/invitation_dtos.dart';

void main() {
  group('Invitation DTOs', () {
    test('parses group invitations list example from docs/api.md and ignores unknown fields',
        () {
      final json = <String, dynamic>{
        'items': [
          {
            'invitationId': '9e8d7c6b-5a4f-4e3d-2c1b-0a9f8e7d6c5b',
            'email': 'lucia@example.com',
            'invitedBy': 'Roberto',
            'createdAt': '2026-11-25T18:00:00Z',
            'expiresAt': '2026-12-02T18:00:00Z',
            'futureField': 'ignored',
          },
          {
            'invitationId': '11111111-2222-4333-8444-555555555555',
            'email': 'ana@example.com',
            'invitedBy': null,
            'createdAt': '2026-11-25T17:00:00Z',
            'expiresAt': '2026-12-02T17:00:00Z',
          },
        ],
      };

      final response = GroupInvitationsResponse.fromJson(json);

      expect(response.items, hasLength(2));
      expect(
        response.items[0].invitationId,
        '9e8d7c6b-5a4f-4e3d-2c1b-0a9f8e7d6c5b',
      );
      expect(response.items[0].email, 'lucia@example.com');
      expect(response.items[0].invitedBy, 'Roberto');
      expect(response.items[0].inviterDisplayName, 'Roberto');
      expect(
        response.items[0].createdAt,
        DateTime.utc(2026, 11, 25, 18, 0, 0),
      );
      expect(
        response.items[0].expiresAt,
        DateTime.utc(2026, 12, 2, 18, 0, 0),
      );

      expect(response.items[1].invitedBy, isNull);
      expect(response.items[1].inviterDisplayName, 'Alguien');
    });

    test('serializes CreateInvitationRequest matching docs/api.md', () {
      const request = CreateInvitationRequest(email: 'lucia@example.com');
      expect(request.toJson(), {'email': 'lucia@example.com'});
    });
  });

  group('validateInvitationEmail', () {
    test('rejects empty and malformed addresses with Spanish errors', () {
      expect(validateInvitationEmail(null), isNotNull);
      expect(validateInvitationEmail(''), isNotNull);
      expect(validateInvitationEmail('   '), isNotNull);
      expect(validateInvitationEmail('sin-arroba'), isNotNull);
      expect(validateInvitationEmail('sin-dominio@'), isNotNull);
      expect(validateInvitationEmail('@ejemplo.com'), isNotNull);
      expect(validateInvitationEmail('persona@ejemplo'), isNotNull);
      expect(validateInvitationEmail('persona@ejemplo.c'), isNotNull);
      expect(validateInvitationEmail('con espacio@ejemplo.com'), isNotNull);
      expect(validateInvitationEmail('dos..puntos@ejemplo.com'), isNotNull);
    });

    test('accepts valid email addresses', () {
      expect(validateInvitationEmail('lucia@example.com'), isNull);
      expect(validateInvitationEmail('  Lucia.Perez+casa@sub.example.es  '), isNull);
    });
  });
}
