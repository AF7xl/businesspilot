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
}
