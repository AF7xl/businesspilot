import 'package:businesspilot/core/theme/app_theme.dart';
import 'package:businesspilot/features/connections/software_catalog.dart';
import 'package:businesspilot/features/connections/software_directory.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('catalog never describes an untested vendor as connected',(){
    expect(softwareCatalog.length,greaterThanOrEqualTo(10));
    expect(softwareCatalog.where((p)=>
      p.availability==ConnectorAvailability.pilot).map((p)=>p.code),
      ['loyverse']);
    expect(softwareCatalog.where((p)=>
      p.availability==ConnectorAvailability.planned).length,
      greaterThanOrEqualTo(5));
    expect(searchSoftwareCatalog('shop').map((p)=>p.code),contains('shopify'));
    expect(searchSoftwareCatalog('accounting').length,greaterThan(2));
    expect(searchSoftwareCatalog('no-such-provider'),isEmpty);
  });

  Widget screen({
    RequestSoftwareConnection? onRequest,
    VoidCallback? onUpload,
  })=>MaterialApp(
    theme:AppTheme.light,
    home:Scaffold(body:SingleChildScrollView(
      child:SoftwareDirectory(
        businessId:'820ef2c6-b666-4dd6-a019-fd286523ed85',
        requestConnection:onRequest,
        onExpenseImport:onUpload??(){},
      ),
    )),
  );

  testWidgets('search and request unimplemented provider without fake connect',
    (tester)async{
    var calls=0;
    String? code;
    await tester.pumpWidget(screen(
      onRequest:(provider,name) async{
        calls++;
        code=provider;
        expect(name,isNull);
        return {
          'success':true,'request_id':'11111111-1111-4111-8111-111111111111',
          'already_requested':false,
        };
      },
    ));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first,'QuickBooks');
    await tester.pumpAndSettle();
    expect(find.text('QuickBooks Online'),findsOneWidget);
    expect(find.text('Not available yet'),findsOneWidget);
    expect(find.text('Connect QuickBooks'),findsNothing);
    await tester.ensureVisible(find.text('Request this connection'));
    await tester.tap(find.text('Request this connection'));
    await tester.pumpAndSettle();
    expect(calls,1);
    expect(code,'quickbooks');
    expect(find.text('Requested'),findsOneWidget);
    expect(find.textContaining('Request saved'),findsOneWidget);
  });

  testWidgets('custom software request needs name and shows a safe response',
    (tester)async{
    String? received;
    await tester.pumpWidget(screen(
      onRequest:(code,name)async{
        expect(code,'other');received=name;
        return {
          'success':true,'request_id':'11111111-1111-4111-8111-111111111111',
          'already_requested':false,
        };
      },
    ));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Request my software'));
    await tester.tap(find.text('Request my software'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Enter the app name'),findsOneWidget);
    await tester.enterText(find.byType(TextField).last,'My local billing app');
    await tester.ensureVisible(find.text('Request my software'));
    await tester.tap(find.text('Request my software'));
    await tester.pumpAndSettle();
    expect(received,'My local billing app');
  });

  testWidgets('file-based option opens import but does not claim an API',
    (tester)async{
    var uploads=0;
    await tester.pumpWidget(screen(onUpload:()=>uploads++));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first,'Tally');
    await tester.pumpAndSettle();
    expect(find.text('File option'),findsOneWidget);
    expect(find.text('Connect TallyPrime'),findsNothing);
    await tester.ensureVisible(find.text('Upload expense CSV'));
    await tester.tap(find.text('Upload expense CSV'));
    await tester.pumpAndSettle();
    expect(uploads,1);
  });

  testWidgets('mobile directory does not overflow', (tester)async {
    tester.view.physicalSize=const Size(360,800);
    tester.view.devicePixelRatio=1;
    addTearDown((){
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();
    expect(find.text('Find your software'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
}
