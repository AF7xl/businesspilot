import 'package:businesspilot/features/home/pending_review_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const businessId = '820ef2c6-b666-4dd6-a019-fd286523ed85';
  Map<String, dynamic> payload({
    required List<Map<String, dynamic>> rows,
    bool more = false,
    int page = 0,
  }) => {
        'success': true,
        'preview_only': true,
        'can_execute': false,
        'database_writes': 0,
        'business_id': businessId,
        'page': page,
        'page_size': 20,
        'more_available': more,
        'rows': rows,
      };

  Map<String, dynamic> pendingSale() => {
        'id': '3eb33235-43b1-4e82-94f0-e5204d2fe90e',
        'reporting_state': 'pending_review',
        'external_transaction_id': 'TEST-RECEIPT',
        'transaction_date': '2026-12-05',
        'transaction_type': 'SALE',
        'currency': 'AED',
        'total_amount': '100.0000',
        'is_cancelled': false,
        'source': {
          'display_name': 'Test spreadsheet',
          'source_kind': 'spreadsheet',
        },
      };

  testWidgets('displays eligible pending transaction and passes safe fields to review',
      (tester) async {
    Map<String, dynamic>? reviewed;
    var refreshCalls = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: PendingReviewPanel(
            businessId: businessId,
            pageLoader: (page) async {
              refreshCalls += 1;
              return payload(rows: [pendingSale()], page: page);
            },
            onReview: (transaction) async {
              reviewed = transaction;
            },
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Needs a quick check'), findsOneWidget);
    expect(find.textContaining('TEST-RECEIPT'), findsOneWidget);
    await tester.tap(find.text('Check sale'));
    await tester.pumpAndSettle();
    expect(reviewed?['transaction_id'], 'TEST-RECEIPT');
    expect(reviewed?['status'], 'pending_review');
    expect(reviewed?['amount'], '100.0000');
    expect(refreshCalls, 2); // Refreshes after any review attempt.
  });

  testWidgets('rejects a non-pending row from an unexpected backend response',
      (tester) async {
    var called = false;
    final invalid = pendingSale()..['reporting_state'] = 'approved';
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PendingReviewPanel(
          businessId: businessId,
          pageLoader: (_) async => payload(rows: [invalid]),
          onReview: (_) async { called = true; },
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('could not load'), findsOneWidget);
    expect(find.text('Check sale'), findsNothing);
    expect(called, isFalse);
  });

  testWidgets('empty page shows no review action',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PendingReviewPanel(
          businessId: businessId,
          pageLoader: (_) async => payload(rows: []),
          onReview: (_) async {},
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('All caught up. Nothing needs checking right now.'), findsOneWidget);
    expect(find.text('Check sale'), findsNothing);
  });
}
