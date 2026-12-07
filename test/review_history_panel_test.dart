import 'package:businesspilot/features/home/review_history_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const business = '820ef2c6-b666-4dd6-a019-fd286523ed85';
  Map<String, dynamic> response({
    required List<Map<String, dynamic>> rows,
    int offset = 0,
    bool more = false,
  }) => {
        'success': true,
        'read_only': true,
        'database_writes': 0,
        'page_limit': 20,
        'page_offset': offset,
        'more_available': more,
        'rows': rows,
      };

  Map<String, dynamic> event() => {
        'event_id': '11111111-1111-4111-8111-111111111111',
        'transaction_id': '22222222-2222-4222-8222-222222222222',
        'external_transaction_id': 'SALE-TEST-100',
        'transaction_date': '2026-12-07',
        'reviewed_at': '2026-12-07T06:45:35Z',
        'previous_state': 'pending_review',
        'current_state': 'approved',
        'decision': 'approved',
        'reviewed_by_owner': true,
        'reason': 'Verified with the original POS receipt',
        'source_name': 'POS staging',
        'currency': 'AED',
        'total_amount': 100,
      };

  testWidgets('renders read-only review history with reason and source',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: ReviewHistoryPanel(
            businessId: business,
            loader: (limit, offset) async =>
                response(rows: [event()], offset: offset),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Transaction review history'), findsOneWidget);
    expect(find.text('Approved'), findsOneWidget);
    expect(find.textContaining('SALE-TEST-100'), findsOneWidget);
    expect(find.textContaining('Verified with the original POS receipt'),
        findsOneWidget);
    expect(find.textContaining('POS staging'), findsOneWidget);
    expect(find.text('Confirm approval'), findsNothing);
    expect(find.text('Confirm exclusion'), findsNothing);
  });

  testWidgets('invalid owner flag hides untrusted audit rows',
      (tester) async {
    final incorrect = event()..['reviewed_by_owner'] = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ReviewHistoryPanel(
          businessId: business,
          loader: (_, offset) async =>
              response(rows: [incorrect], offset: offset),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('could not be loaded'), findsOneWidget);
    expect(find.text('Approved'), findsNothing);
  });

  testWidgets('empty history explains no decisions yet',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ReviewHistoryPanel(
          businessId: business,
          loader: (_, offset) async => response(rows: [], offset: offset),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('No review decisions have been recorded yet.'),
        findsOneWidget);
  });

  testWidgets('refresh revision triggers a new read-only history load',
      (tester) async {
    var calls = 0;
    Future<Map<String, dynamic>> load(int limit, int offset) async {
      calls++;
      return response(rows: [event()], offset: offset);
    }
    Widget screen(int revision) => MaterialApp(
          home: Scaffold(
            body: ReviewHistoryPanel(
              businessId: business,
              refreshRevision: revision,
              loader: load,
            ),
          ),
        );
    await tester.pumpWidget(screen(0));
    await tester.pumpAndSettle();
    expect(calls, 1);
    await tester.pumpWidget(screen(1));
    await tester.pumpAndSettle();
    expect(calls, 2);
  });
}
