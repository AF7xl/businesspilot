import 'dart:convert';

import 'package:businesspilot/features/expenses/expense_insights_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const csv = 'Expense ID,Expense Date,Cost,Currency Code,Expense Category,Supplier,Notes\n'
    'TEST045-1,2026-12-01,125.50,AED,Materials,Vendor,Tools\n'
    'TEST045-2,2026-12-02,20,AED,Travel,Taxi,Fare\n';

  Map<String,dynamic> insights({int count=0}) => {
    'success':true,'read_only':true,'database_writes':0,
    'expense_count':count,
    'currency_totals':count==0?[]:[
      {'currency':'AED','total':145.5,'count':2}],
    'categories':count==0?[]:[
      {'currency':'AED','total':125.5,'category':'Materials','count':1},
      {'currency':'AED','total':20,'category':'Travel','count':1}],
    'months':count==0?[]:[
      {'currency':'AED','month':'2026-12','total':145.5}],
    'recent_imports':count==0?[]:[
      {'file_name':'test.csv','created_at':'2026-12-07','imported':2,'skipped':0}],
  };

  testWidgets('complete expense import is previewed, cancelled, confirmed and refreshed',
    (tester) async {
      var imported=0;
      var requests=0;
      await tester.pumpWidget(MaterialApp(home:Scaffold(
        body:SingleChildScrollView(child:ExpenseInsightsPage(
          businessId:'11111111-1111-4111-8111-111111111111',
          insightsLoader:() async {
            requests++;
            return insights(count:imported);
          },
          fileSelector:() async=>ExpenseFile('test.csv',utf8.encode(csv)),
          importer:(batchId,filename,rows) async {
            expect(batchId,isNotEmpty);
            expect(filename,'test.csv');
            expect(rows.length,2);
            imported+=rows.length;
            return {
              'success':true,'batch_id':batchId,'submitted':rows.length,
              'imported':2,'skipped':0,
            };
          },
        )),
      )));
      await tester.pumpAndSettle();
      expect(find.textContaining('No expenses imported'),findsOneWidget);

      await tester.tap(find.text('Choose expense CSV'));
      await tester.pumpAndSettle();
      expect(find.textContaining('All 2 rows are valid.'),findsOneWidget);
      expect(find.text('Import all validated expenses'),findsOneWidget);

      await tester.ensureVisible(find.text('Import all validated expenses'));
      await tester.tap(find.text('Import all validated expenses'));
      await tester.pumpAndSettle();
      expect(find.text('Import verified expense records?'),findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(imported,0);

      await tester.ensureVisible(find.text('Import all validated expenses'));
      await tester.tap(find.text('Import all validated expenses'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm import'));
      await tester.pumpAndSettle();
      expect(imported,2);
      expect(requests,2);
      expect(find.textContaining('Imported 2 new expense'),findsOneWidget);
      expect(find.textContaining('145.5'),findsWidgets);
    },
  );

  testWidgets('invalid file blocks confirmation and never invokes backend',
    (tester) async {
      var called=false;
      await tester.pumpWidget(MaterialApp(home:Scaffold(
        body:SingleChildScrollView(child:ExpenseInsightsPage(
          businessId:'11111111-1111-4111-8111-111111111111',
          insightsLoader:() async=>insights(),
          fileSelector:() async=>ExpenseFile('bad.csv',utf8.encode(
            csv.replaceFirst('2026-12-02,20','2026-12-02,-20'))),
          importer:(_,__,___) async {
            called=true;
            return {};
          },
        )),
      )));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose expense CSV'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Validation failed.'),findsOneWidget);
      expect(find.text('Import all validated expenses'),findsNothing);
      expect(called,false);
    },
  );
}
