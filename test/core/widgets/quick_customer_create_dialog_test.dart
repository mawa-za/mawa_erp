import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mawa_erp/core/widgets/quick_customer_create_dialog.dart';
import 'package:mawa_erp/core/widgets/quick_customer_payload.dart';
import 'package:mawa_erp/features/partners/models/partner.dart';

void main() {
  group('Quick create customer payload (MWE-296)', () {
    test('individual saves personal names and CUSTOMER role', () {
      final payload = buildQuickCustomerPayload(
        partnerType: 'INDIVIDUAL',
        firstNames: ' Jane Mary ',
        surname: ' Doe ',
        organisationName: 'Should not be used',
        contactNumber: ' 0825551234 ',
        email: ' jane@example.com ',
      );
      expect(payload['partnerType'], 'INDIVIDUAL');
      expect(payload['partnerRole'], 'CUSTOMER');
      expect(payload['name1'], 'DOE');
      expect(payload['name2'], 'JANE MARY');
      expect(payload['name3'], '');
      expect(payload['email'], 'jane@example.com');
      expect(payload['contactNumber'], '0825551234');
    });

    test('organisation saves registered name without personal names', () {
      final payload = buildQuickCustomerPayload(
        partnerType: 'ORGANISATION',
        firstNames: 'Stale individual first name',
        surname: 'Stale individual surname',
        organisationName: ' Acme Traders (Pty) Ltd ',
        contactNumber: '',
        email: ' accounts@acme.co.za ',
      );
      expect(payload['partnerType'], 'ORGANISATION');
      expect(payload['partnerRole'], 'CUSTOMER');
      expect(payload['name1'], 'ACME TRADERS (PTY) LTD');
      expect(payload['name2'], '');
      expect(payload['name3'], '');
      expect(payload['contactNumber'], isNull);
      expect(payload['email'], 'accounts@acme.co.za');
    });

    test('created organisation partner displays organisation name', () {
      final created = Partner.fromJson({
        'partnerId': 'PARTNER-TEST',
        'partnerNo': '100001',
        'partnerType': 'ORGANISATION',
        'name1': 'ACME TRADERS',
        'name2': '',
        'name3': '',
      });
      expect(created.type, 'ORGANISATION');
      expect(created.fullName, 'ACME TRADERS');
    });

    test('unsupported partner type is rejected', () {
      expect(
        () => buildQuickCustomerPayload(
          partnerType: 'GROUP',
          firstNames: '',
          surname: '',
          organisationName: '',
          contactNumber: '',
          email: '',
        ),
        throwsArgumentError,
      );
    });
  });

  group('Quick create customer dialog (MWE-296)', () {
    testWidgets('defaults to Individual and switches to Organisation',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: QuickCustomerCreateDialog())),
      );
      expect(find.byKey(const ValueKey('quick-customer-first-names')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('quick-customer-surname')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('quick-customer-organisation-name')),
          findsNothing);

      await tester.tap(find.text('Organisation'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('quick-customer-organisation-name')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('quick-customer-first-names')),
          findsNothing);
      expect(find.byKey(const ValueKey('quick-customer-surname')),
          findsNothing);
    });

    testWidgets('organisation name and at least one contact are required',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: QuickCustomerCreateDialog())),
      );
      await tester.tap(find.text('Organisation'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create Customer'));
      await tester.pumpAndSettle();
      expect(find.text('Organisation name is required'), findsOneWidget);
      expect(find.text('Enter a contact number or email address'),
          findsOneWidget);
    });
  });
}
