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
          expensePreflight:(rows)async=>{
            'success':true,'read_only':true,'database_writes':0,
            'submitted':rows.length,'new_rows':rows.length,
            'already_posted':0,'possible_overlaps':[],
            'id_conflicts':[],'requires_manual_review':false,
            'partial_data':true,
          },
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
      expect(find.textContaining('No expenses here yet'),findsOneWidget);

      await tester.tap(find.text('Choose a file'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Your 2 rows look good.'),findsOneWidget);
      expect(find.text('Add these expenses'),findsOneWidget);

      await tester.ensureVisible(find.text('Add these expenses'));
      await tester.tap(find.text('Add these expenses'));
      await tester.pumpAndSettle();
      expect(find.text('Add these expenses?'),findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(imported,0);

      await tester.ensureVisible(find.text('Add these expenses'));
      await tester.tap(find.text('Add these expenses'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Yes, add expenses'));
      await tester.pumpAndSettle();
      expect(imported,2);
      expect(requests,2);
      expect(find.textContaining('Added 2 expenses'),findsOneWidget);
      expect(find.textContaining('145.50'),findsWidgets);
      expect(find.textContaining('Partial coverage:'),findsOneWidget);
      expect(find.textContaining('Recorded spending, at a glance'),findsOneWidget);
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
      await tester.tap(find.text('Choose a file'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Some rows need fixing.'),findsOneWidget);
      expect(find.text('Add these expenses'),findsNothing);
      expect(called,false);
    },
  );
  testWidgets('generic expense preflight blocks possible duplicate file',
    (tester)async{
    var importCount=0;
    await tester.pumpWidget(MaterialApp(home:Scaffold(
      body:SingleChildScrollView(child:ExpenseInsightsPage(
        businessId:'11111111-1111-4111-8111-111111111111',
        insightsLoader:()async=>insights(),
        fileSelector:()async=>ExpenseFile('test.csv',utf8.encode(csv)),
        expensePreflight:(rows)async=>{
          'success':true,'read_only':true,'database_writes':0,
          'submitted':rows.length,'new_rows':rows.length,
          'already_posted':0,'requires_manual_review':true,
          'id_conflicts':[],
          'possible_overlaps':[{'row':2,'code':'possible_cross_file_overlap'}],
        },
        importer:(batchId,filename,rows)async{
          importCount++;
          return {};
        },
      )),
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose a file'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Add these expenses'));
    await tester.tap(find.text('Add these expenses'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Expense import blocked'),findsOneWidget);
    expect(find.text('Add these expenses?'),findsNothing);
    expect(importCount,0);
  });

  testWidgets('suspected day-month inversion flags monthly analytics',
    (tester)async{
    final suspicious=insights(count:2)
      ..['date_quality']={
        'suspected_day_month_inversion':true,
        'same_day':10,'affected_count':35,'month_count':8,
      };
    await tester.pumpWidget(MaterialApp(home:Scaffold(
      body:SingleChildScrollView(child:ExpenseInsightsPage(
        businessId:'11111111-1111-4111-8111-111111111111',
        insightsLoader:()async=>suspicious,
      )),
    )));
    await tester.pumpAndSettle();
    expect(find.textContaining('Date quality warning:'),findsOneWidget);
    expect(find.textContaining('Monthly figures are not reliable'),
      findsOneWidget);
    expect(find.textContaining('Compare months with complete records'),
      findsNothing);
  });

}
