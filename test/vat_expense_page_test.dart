import 'dart:convert';

import 'package:businesspilot/core/theme/app_theme.dart';
import 'package:businesspilot/features/expenses/expense_insights_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main(){
  const vat='DATE,EXPENSE,WHERE,INV AMT,VAT,TOT AMOUNT,Column7,Column8\n'
    '46063,PETROL,10695,127.22,6.361,133.581,,\n'
    '10/102026,CAR WASH,NAS VILLA,47.62,2.381,50.001,,\n';
  Map<String,dynamic> empty()=>{
    'success':true,'read_only':true,'database_writes':0,
    'currency_totals':[],'categories':[],'months':[],
    'recent_imports':[],'expense_count':0,
  };
  testWidgets('VAT report asks for currency, amount basis and explicit approval',
    (tester)async{
    var calls=0;
    await tester.pumpWidget(MaterialApp(theme:AppTheme.light,
      home:Scaffold(body:SingleChildScrollView(
        child:ExpenseInsightsPage(
          businessId:'11111111-1111-4111-8111-111111111111',
          insightsLoader:()async=>empty(),
          fileSelector:()async=>ExpenseFile('VAT.csv',utf8.encode(vat)),
          vatPreflight:(rows,basis)async=>{
            'success':true,'read_only':true,'database_writes':0,
            'submitted':rows.length,'new_rows':rows.length,
            'already_posted':0,'possible_overlaps':[],
            'id_conflicts':[],'requires_manual_review':false,
            'partial_data':true,
          },
          vatImporter:(batch,file,rows,basis)async{
            calls++;
            expect(basis,'gross');
            expect(file,'VAT.csv');
            expect(rows.length,2);
            expect(rows.first['gross_amount'],'133.5810');
            return {
              'success':true,'batch_id':batch,'submitted':2,
              'imported':2,'skipped':0,'vat_breakdown_saved':true,
            };
          },
        ),
      )),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose a file'));
    await tester.pumpAndSettle();
    expect(find.text('VAT Expense Report'),findsOneWidget);
    expect(find.text('Import VAT expenses'),findsNothing);
    await tester.ensureVisible(find.byKey(const ValueKey('vat_currency')));
    await tester.tap(find.byKey(const ValueKey('vat_currency')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('AED — UAE dirham').last);
    await tester.pumpAndSettle();
    expect(find.text('Use 10/10/2026 for row 3'),findsOneWidget);
    expect(find.text('Import VAT expenses'),findsNothing);
    await tester.ensureVisible(find.text('Use 10/10/2026 for row 3'));
    await tester.tap(find.text('Use 10/10/2026 for row 3'));
    await tester.pumpAndSettle();
    expect(find.text('Import VAT expenses'),findsOneWidget);
    await tester.ensureVisible(find.text('Import VAT expenses'));
    await tester.tap(find.text('Import VAT expenses'));
    await tester.pumpAndSettle();
    expect(find.text('Import VAT expenses?'),findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(calls,0);
    await tester.ensureVisible(find.text('Import VAT expenses'));
    await tester.tap(find.text('Import VAT expenses'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm import'));
    await tester.pumpAndSettle();
    expect(calls,1);
  });
  testWidgets('manual VAT date correction is confirmed before validation',
    (tester)async{
    const csv='DATE,EXPENSE,WHERE,INV AMT,VAT,TOT AMOUNT\n'
      'not-a-date,PETROL,Station,100,5,105\n';
    await tester.pumpWidget(MaterialApp(theme:AppTheme.light,
      home:Scaffold(body:SingleChildScrollView(
        child:ExpenseInsightsPage(
          businessId:'11111111-1111-4111-8111-111111111111',
          insightsLoader:()async=>empty(),
          fileSelector:()async=>ExpenseFile('VAT.csv',utf8.encode(csv)),
        ),
      )),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose a file'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('vat_currency')));
    await tester.tap(find.byKey(const ValueKey('vat_currency')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('AED — UAE dirham').last);
    await tester.pumpAndSettle();
    expect(find.text('Correct unrecognized dates'),findsOneWidget);
    expect(find.textContaining('not-a-date'),findsWidgets);
    expect(find.text('Import VAT expenses'),findsNothing);
    final entry=find.byKey(const ValueKey('vat_manual_date_2'));
    await tester.ensureVisible(entry);
    await tester.enterText(entry,'2026-02-10');
    await tester.ensureVisible(find.text('Confirm row 2'));
    await tester.tap(find.text('Confirm row 2'));
    await tester.pumpAndSettle();
    expect(find.text('Confirm row 2 date?'),findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Import VAT expenses'),findsNothing);
    await tester.ensureVisible(find.text('Confirm row 2'));
    await tester.tap(find.text('Confirm row 2'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm date'));
    await tester.pumpAndSettle();
    expect(find.text('Import VAT expenses'),findsOneWidget);
  });

  testWidgets('VAT cross-file overlap blocks accounting import',
    (tester)async{
    const csv='DATE,EXPENSE,WHERE,INV AMT,VAT,TOT AMOUNT\n'
      '2026-02-10,PETROL,Station,100,5,105\n';
    var imported=0;
    await tester.pumpWidget(MaterialApp(theme:AppTheme.light,
      home:Scaffold(body:SingleChildScrollView(
        child:ExpenseInsightsPage(
          businessId:'11111111-1111-4111-8111-111111111111',
          insightsLoader:()async=>empty(),
          fileSelector:()async=>ExpenseFile('VAT.csv',utf8.encode(csv)),
          vatPreflight:(rows,basis)async=>{
            'success':true,'read_only':true,'database_writes':0,
            'submitted':1,'new_rows':1,'already_posted':0,
            'possible_overlaps':[{'row':2,'code':'possible_cross_file_overlap'}],
            'id_conflicts':[],'requires_manual_review':true,
          },
          vatImporter:(batch,file,rows,basis)async{
            imported++;
            return {};
          },
        ),
      )),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose a file'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('vat_currency')));
    await tester.tap(find.byKey(const ValueKey('vat_currency')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('AED — UAE dirham').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Import VAT expenses'));
    await tester.tap(find.text('Import VAT expenses'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Import blocked'),findsOneWidget);
    expect(find.text('Import VAT expenses?'),findsNothing);
    expect(imported,0);
  });

  testWidgets('owner can record separate petrol purchases without posting',
    (tester)async{
    const csv='DATE,EXPENSE,WHERE,INV AMT,VAT,TOT AMOUNT\n'
      '2026-02-10,PETROL,Station,100,5,105\n'
      '2026-02-10,PETROL,Station,100,5,105\n';
    var decisions=0;
    var financialImports=0;
    await tester.pumpWidget(MaterialApp(theme:AppTheme.light,
      home:Scaffold(body:SingleChildScrollView(
        child:ExpenseInsightsPage(
          businessId:'11111111-1111-4111-8111-111111111111',
          insightsLoader:()async=>empty(),
          fileSelector:()async=>ExpenseFile('VAT.csv',utf8.encode(csv)),
          vatPreflight:(rows,basis)async=>{
            'success':true,'read_only':true,'database_writes':0,
            'submitted':2,'new_rows':2,'already_posted':0,
            'possible_overlaps':[{
              'row':3,'matching_source_row':2,
              'code':'possible_within_file_overlap',
            }],
            'id_conflicts':[],'requires_manual_review':true,
          },
          vatDecisionSaver:(rows,basis,row,match,decision,reason,reference)async{
            decisions++;
            expect(row,3);
            expect(match,2);
            expect(decision,'separate_purchase');
            expect(reason.length,greaterThanOrEqualTo(15));
            expect(reference,isNotEmpty);
            return {'success':true,
              'decision_id':'11111111-1111-4111-8111-111111111111',
              'source_row':row,'matching_source_row':match,
              'decision':decision,'financial_records_posted':0};
          },
          vatImporter:(batch,file,rows,basis)async{
            financialImports++;
            return {};
          },
        ),
      )),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose a file'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('vat_currency')));
    await tester.tap(find.byKey(const ValueKey('vat_currency')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('AED — UAE dirham').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Import VAT expenses'));
    await tester.tap(find.text('Import VAT expenses'));
    await tester.pumpAndSettle();
    expect(financialImports,0);
    final review=find.byKey(const ValueKey('vat_review_row_3'));
    await tester.ensureVisible(review);
    await tester.tap(review);
    await tester.pumpAndSettle();
    expect(find.text('Review rows 2 and 3'),findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('vat_overlap_decision')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Two legitimate separate purchases').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('vat_overlap_reason')),
      'Driver refueled twice on the same day with distinct receipts.');
    await tester.enterText(find.byKey(const ValueKey('vat_overlap_evidence')),
      'Receipt morning-01 and evening-02');
    await tester.tap(find.byKey(const ValueKey('save_vat_overlap_decision')));
    await tester.pumpAndSettle();
    expect(decisions,1);
    expect(financialImports,0);
    expect(find.textContaining('No expenses were posted'),findsWidgets);
  });
  testWidgets('approved same-day fuel purchase can use reviewed posting',
    (tester)async{
    const source='DATE,EXPENSE,WHERE,INV AMT,VAT,TOT AMOUNT\n'
      '2026-02-10,PETROL,Station,100,5,105\n'
      '2026-02-10,PETROL,Station,100,5,105\n';
    var saved=0,posted=0;
    await tester.pumpWidget(MaterialApp(theme:AppTheme.light,
      home:Scaffold(body:SingleChildScrollView(
        child:ExpenseInsightsPage(
          businessId:'11111111-1111-4111-8111-111111111111',
          insightsLoader:()async=>empty(),
          fileSelector:()async=>ExpenseFile('VAT.csv',utf8.encode(source)),
          vatPreflight:(rows,basis)async=>{
            'success':true,'read_only':true,'database_writes':0,
            'submitted':2,'new_rows':2,'already_posted':0,
            'possible_overlaps':[{
              'row':3,'matching_source_row':2,
              'code':'possible_within_file_overlap',
            }],
            'id_conflicts':[],'requires_manual_review':true,
          },
          vatDecisionLoader:(rows,basis)async=>{
            'success':true,'read_only':true,'database_writes':0,
            'financial_records_posted':0,
            'decisions':saved==0?[]:[{
              'source_row':3,'matching_source_row':2,
              'decision':'separate_purchase',
              'evidence_reference':'Two distinct receipt times',
            }],
          },
          vatDecisionSaver:(rows,basis,row,match,decision,reason,reference)async{
            saved++;
            return {'success':true,
              'decision_id':'11111111-1111-4111-8111-111111111111',
              'source_row':row,'matching_source_row':match,
              'decision':decision,'financial_records_posted':0};
          },
          vatReviewedImporter:(batch,file,rows,basis)async{
            posted++;
            expect(rows.length,2);
            expect(basis,'gross');
            return {'success':true,'reconciled':true,
              'batch_id':batch,'submitted':2,'imported':2,'skipped':0,
              'excluded':0,'vat_breakdown_saved':true,
              'reviewed_decisions':['11111111-1111-4111-8111-111111111111']};
          },
        ),
      )),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose a file'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('vat_currency')));
    await tester.tap(find.byKey(const ValueKey('vat_currency')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('AED — UAE dirham').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Import VAT expenses'));
    await tester.tap(find.text('Import VAT expenses'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('vat_import_after_reconciliation')),
      findsNothing);
    final review=find.byKey(const ValueKey('vat_review_row_3'));
    await tester.ensureVisible(review);
    await tester.tap(review);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('vat_overlap_decision')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Two legitimate separate purchases').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('vat_overlap_reason')),
      'These purchases have different petrol station receipts.');
    await tester.enterText(find.byKey(const ValueKey('vat_overlap_evidence')),
      'Receipts morning and evening confirmed');
    await tester.tap(find.byKey(const ValueKey('save_vat_overlap_decision')));
    await tester.pumpAndSettle();
    expect(saved,1);
    expect(posted,0);
    final proceed=find.byKey(const ValueKey('vat_import_after_reconciliation'));
    await tester.ensureVisible(proceed);
    await tester.tap(proceed);
    await tester.pumpAndSettle();
    expect(find.text('Approve reconciled VAT import?'),findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(posted,0);
    await tester.ensureVisible(proceed);
    await tester.tap(proceed);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm reviewed import'));
    await tester.pumpAndSettle();
    expect(posted,1);
    expect(find.textContaining('Reviewed VAT import:'),findsOneWidget);
  });


}
