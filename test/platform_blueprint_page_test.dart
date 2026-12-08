import 'package:businesspilot/core/theme/app_theme.dart';
import 'package:businesspilot/features/home/premium_home_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main(){
  final business=<String,dynamic>{
    'id':'11111111-1111-4111-8111-111111111111',
    'name':'Blueprint Test Co','currency':'AED',
  };
  Future<Map<String,dynamic>> fakeRead()async=> {
    'success':true,'read_only':true,'database_writes':0,
    'expense_count':0,'currency_totals':[],
    'recent_imports':[],
  };
  for(final width in [360.0,768.0,1280.0]){
    testWidgets('F1 blueprint is navigable and read-only at ${width.toInt()}px',
      (tester)async{
      tester.view.physicalSize=Size(width,900);
      tester.view.devicePixelRatio=1;
      addTearDown((){
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(MaterialApp(theme:AppTheme.light,
        home:HomePage(business:business,
          overviewReader:fakeRead,onSignOut:()async{})));
      await tester.pumpAndSettle();
      if(width<910){
        await tester.tap(find.byTooltip('Open navigation menu'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byKey(const ValueKey('nav_blueprint')));
      await tester.pumpAndSettle();
      expect(find.text('Platform Blueprint'),findsWidgets);
      expect(find.textContaining('Design blueprint only'),findsOneWidget);
      expect(find.text('Data Hub'),findsWidgets);
      await tester.ensureVisible(find.byKey(const ValueKey('blueprint_doctor')));
      await tester.tap(find.byKey(const ValueKey('blueprint_doctor')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Example issue'),findsOneWidget);
      expect(find.textContaining('PETROL'),findsWidgets);
      await tester.ensureVisible(find.byKey(const ValueKey('blueprint_analytics')));
      await tester.tap(find.byKey(const ValueKey('blueprint_analytics')));
      await tester.pumpAndSettle();
      expect(find.text('Trusted metrics'),findsOneWidget);
      for(final entry in <String,String>{
        'automation':'Scheduled ingestion',
        'intelligence':'Ask BusinessPilot',
        'hub':'Universal upload',
      }.entries){
        final choice=find.byKey(ValueKey('blueprint_${entry.key}'));
        await tester.ensureVisible(choice);
        await tester.tap(choice);
        await tester.pumpAndSettle();
        expect(find.text(entry.value),findsOneWidget);
        expect(find.textContaining('Design blueprint only'),findsOneWidget);
        expect(tester.takeException(),isNull);
      }
      expect(tester.takeException(),isNull);
    });
  }
}
