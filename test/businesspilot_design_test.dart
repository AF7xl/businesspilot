import 'dart:convert';

import 'package:businesspilot/core/theme/app_theme.dart';
import 'package:businesspilot/features/expenses/expense_insights_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const sample='Expense ID,Expense Date,Cost,Currency Code,Expense Category,Supplier,Notes\n'
      'BP-UX-01,2026-12-01,125.50,AED,Materials,Sample Supplier,Tools\n';

  Map<String,dynamic> data() => {
    'success':true,'read_only':true,'database_writes':0,
    'expense_count':1,
    'currency_totals':[{'currency':'AED','total':125.5,'count':1}],
    'categories':[{'currency':'AED','category':'Materials',
      'total':125.5,'count':1}],
    'months':[{'currency':'AED','month':'2026-12','total':125.5}],
    'recent_imports':[],
  };

  for (final size in [
    const Size(360,800),
    const Size(430,900),
    const Size(1280,800),
  ]) {
    testWidgets('Expense design is readable at ${size.width.toInt()} px',
      (tester) async {
        await tester.view.physicalSize;
        tester.view.physicalSize=size;
        tester.view.devicePixelRatio=1;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        await tester.pumpWidget(MaterialApp(
          theme:AppTheme.light,
          home:Scaffold(body:SingleChildScrollView(
            child:Padding(
              padding:const EdgeInsets.all(12),
              child:ExpenseInsightsPage(
                businessId:'11111111-1111-4111-8111-111111111111',
                insightsLoader:() async=>data(),
                fileSelector:() async=>ExpenseFile('sample.csv',utf8.encode(sample)),
                importer:(_,__,___) async=>{},
              ),
            ),
          )),
        ));
        await tester.pumpAndSettle();
        expect(find.text('Understand your spending'),findsOneWidget);
        expect(find.text('What stands out'),findsOneWidget);
        expect(find.textContaining('125.50'),findsWidgets);
        expect(tester.takeException(),isNull);

        await tester.ensureVisible(find.text('Choose a file'));
        await tester.tap(find.text('Choose a file'));
        await tester.pumpAndSettle();
        expect(find.text('2. Check your file'),findsOneWidget);
        expect(find.textContaining('All 1 rows look good.'),findsOneWidget);
        expect(tester.takeException(),isNull);
      });
  }

  testWidgets('theme uses a calm premium palette and rounded controls',
    (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme:AppTheme.light,
        home:Scaffold(body:Center(
          child:FilledButton(
            onPressed:(){},
            child:const Text('Continue'),
          ),
        )),
      ));
      final context=tester.element(find.byType(FilledButton));
      expect(Theme.of(context).colorScheme.primary,AppColors.blue);
      expect(Theme.of(context).scaffoldBackgroundColor,AppColors.canvas);
      expect(find.text('Continue'),findsOneWidget);
    });
}
