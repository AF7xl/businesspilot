import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:businesspilot/features/home/transaction_review_flow.dart';

void main() {
  testWidgets('transaction review needs a reason and can cancel without a write',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(builder: (context) {
          return TextButton(
            onPressed: () {
              reviewBusinessTransaction(
                context: context,
                businessId: '11111111-1111-4111-8111-111111111111',
                transaction: {
                  'id': '22222222-2222-4222-8222-222222222222',
                  'status': 'pending_review',
                  'transaction_id': 'RECEIPT-1',
                  'amount': '100.00',
                  'currency': 'AED',
                  'cancelled': false,
                },
              );
            },
            child: const Text('Start review'),
          );
        }),
      ),
    ));

    await tester.tap(find.text('Start review'));
    await tester.pumpAndSettle();
    expect(find.text('Review transaction'), findsOneWidget);
    expect(find.text('Approve for reports'), findsOneWidget);
    expect(find.text('Exclude from reports'), findsOneWidget);

    await tester.tap(find.text('Check decision'));
    await tester.pumpAndSettle();
    expect(find.text('Enter 12–1000 characters.'), findsOneWidget);
    expect(find.text('Review transaction'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Review transaction'), findsNothing);
  });

  testWidgets('non-pending transactions are rejected before a server call',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(builder: (context) {
          return TextButton(
            onPressed: () {
              reviewBusinessTransaction(
                context: context,
                businessId: '11111111-1111-4111-8111-111111111111',
                transaction: {
                  'id': '22222222-2222-4222-8222-222222222222',
                  'status': 'approved',
                },
              );
            },
            child: const Text('Start review'),
          );
        }),
      ),
    ));
    await tester.tap(find.text('Start review'));
    await tester.pumpAndSettle();
    expect(find.text('Review transaction'), findsNothing);
    expect(find.textContaining('not eligible for review'), findsOneWidget);
  });
}
