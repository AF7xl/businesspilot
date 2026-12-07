import 'package:businesspilot/core/theme/app_theme.dart';
import 'package:businesspilot/features/auth/auth_page.dart';
import 'package:businesspilot/features/business/business_onboarding_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main(){
  for(final size in [const Size(360,780), const Size(430,900),const Size(1280,880)]){
    testWidgets('sign-in and create-account remain readable at ${size.width.toInt()}px',
      (tester)async{
      tester.view.physicalSize=size;
      tester.view.devicePixelRatio=1;
      addTearDown((){
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(MaterialApp(theme:AppTheme.light,
        home:const AuthPage()));
      await tester.pumpAndSettle();
      expect(find.text('Welcome to BusinessPilot'),findsOneWidget);
      expect(find.text('Sign in'),findsWidgets);
      expect(tester.takeException(),isNull);
      await tester.ensureVisible(find.text('Create account').last);
      await tester.tap(find.text('Create account').last);
      await tester.pumpAndSettle();
      expect(find.text('Your business starts here'),findsOneWidget);
      expect(tester.takeException(),isNull);
    });
  }

  testWidgets('onboarding has no technical diagnostics and works at 360px',
    (tester)async{
    tester.view.physicalSize=const Size(360,800);
    tester.view.devicePixelRatio=1;
    addTearDown((){
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(MaterialApp(theme:AppTheme.light,
      home:BusinessOnboardingPage(onCreated:(){})));
    await tester.pumpAndSettle();
    expect(find.text('Create Your Business Workspace'),findsOneWidget);
    expect(find.text('Business name'),findsOneWidget);
    expect(find.text('RLS'),findsNothing);
    expect(tester.takeException(),isNull);
  });
}
