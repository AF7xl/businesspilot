import 'package:businesspilot/core/theme/app_theme.dart';
import 'package:businesspilot/features/home/premium_home_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main(){
  Map<String,dynamic> report()=>{
    'success':true,'read_only':true,'database_writes':0,
    'expense_count':3,
    'currency_totals':[
      {'currency':'AED','total':120.25,'count':2},
      {'currency':'INR','total':40.5,'count':1},
    ],
    'recent_imports':[],
  };
  final business=<String,dynamic>{
    'id':'11111111-1111-4111-8111-111111111111',
    'name':'Sample Trading',
    'currency':'AED','industry':'retail','country_code':'AE',
    'timezone':'Asia/Dubai',
  };
  Widget app({
    OverviewReader? reader,
    Future<void> Function()? signOut,
  })=>MaterialApp(theme:AppTheme.light,home:HomePage(
    business:business,
    overviewReader:reader??()async=>report(),
    onSignOut:signOut??()async{},
  ));

  for(final size in [
    const Size(360,800),
    const Size(430,900),
    const Size(768,900),
    const Size(1280,850),
    const Size(1920,1080),
  ]){
    testWidgets('premium workspace and focused navigation at ${size.width.toInt()}px',
      (tester)async{
      tester.view.physicalSize=size;
      tester.view.devicePixelRatio=1;
      addTearDown((){
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      expect(find.text('Sample Trading'),findsWidgets);
      expect(find.text('Business Overview'),findsWidgets);
      expect(find.text('120.25'),findsOneWidget);
      expect(find.text('40.50'),findsOneWidget);
      expect(find.text('Sales Analytics'),findsNothing);
      expect(find.text('Ask BusinessPilot'),findsNothing);
      expect(find.text('Developer diagnostics'),findsNothing);
      expect(find.text('Loyverse'),findsNothing);
      expect(tester.takeException(),isNull);

      await tester.ensureVisible(find.byKey(const ValueKey('hero_upload')));
      await tester.tap(find.byKey(const ValueKey('hero_upload')));
      await tester.pumpAndSettle();
      expect(find.text('Data Workspace'),findsWidgets);
      expect(find.text('Unified upload is being built'),findsOneWidget);
      expect(find.byKey(const ValueKey('upload_expenses_tab')),findsNothing);
      await tester.ensureVisible(
        find.byKey(const ValueKey('toggle_existing_import_tools')));
      await tester.tap(
        find.byKey(const ValueKey('toggle_existing_import_tools')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('upload_expenses_tab')),findsOneWidget);
      expect(find.byKey(const ValueKey('upload_other_tab')),findsOneWidget);
      expect(tester.takeException(),isNull);
    });
  }

  testWidgets('mobile drawer navigates and closes without hiding content',
    (tester) async {
    tester.view.physicalSize=const Size(360,800);
    tester.view.devicePixelRatio=1;
    addTearDown((){
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('nav_settings')),findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('nav_settings')));
    await tester.pumpAndSettle();
    expect(find.text('Business Profile'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });

  testWidgets('settings shows only business details and working sign out',
    (tester)async{
    var signedOut=0;
    await tester.pumpWidget(app(signOut:()async{signedOut++;}));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mobile_account')));
    await tester.pumpAndSettle();
    expect(find.text('Business Profile'),findsOneWidget);
    expect(find.text('Developer diagnostics'),findsNothing);
    await tester.ensureVisible(find.text('Sign out').last);
    await tester.tap(find.text('Sign out').last);
    await tester.pumpAndSettle();
    expect(signedOut,1);
  });

  testWidgets('failed report is not displayed as zero', (tester)async{
    await tester.pumpWidget(app(reader:()async=>throw StateError('offline')));
    await tester.pumpAndSettle();
    expect(find.textContaining('could not be loaded'),findsOneWidget);
    expect(find.text('Recorded spending'),findsNothing);
    expect(find.text('—'),findsWidgets);
    expect(tester.takeException(),isNull);
  });

  testWidgets('invalid analytics reply never appears as financial data',
    (tester)async{
    await tester.pumpWidget(app(reader:()async=>{
      'success':true,'read_only':false,'database_writes':1,
      'expense_count':999999,'currency_totals':[],
      'recent_imports':[],
    }));
    await tester.pumpAndSettle();
    expect(find.text('999999'),findsNothing);
    expect(find.textContaining('could not be loaded'),findsOneWidget);
  });
}
