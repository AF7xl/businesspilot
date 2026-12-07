import 'package:businesspilot/features/connections/data_connections_panel.dart';
import 'package:businesspilot/core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Map<String,dynamic> status(String value)=>{
    'status':value,'last_synced_at':null,
  };

  Widget page({
    required String connectionStatus,
    Future<Map<String,dynamic>> Function()? start,
    Future<bool> Function(Uri)? open,
    VoidCallback? upload,
  })=>MaterialApp(theme:AppTheme.light,home:Scaffold(
    body:SingleChildScrollView(child:DataConnectionsPanel(
      businessId:'11111111-1111-4111-8111-111111111111',
      statusReader:() async=>status(connectionStatus),
      startLoyverse:start,
      openExternal:open,
      onExpenseImport:upload??(){},
      advancedTools:const Text('Advanced support tools available'),
    )),
  ));

  testWidgets('one clear connection action launches verified Loyverse authorization',
    (tester) async {
    var called=0;
    Uri? opened;
    await tester.pumpWidget(page(
      connectionStatus:'not_connected',
      start:() async{
        called++;
        return {
          'success':true,
          'authorization_url':'https://api.loyverse.com/oauth/authorize'
            '?response_type=code&state=securestate123&client_id=example',
        };
      },
      open:(url)async{opened=url;return true;},
    ));
    await tester.pumpAndSettle();
    expect(find.text('Data Connections'),findsOneWidget);
    expect(find.text('Connect Loyverse'),findsOneWidget);
    expect(find.text('Not connected'),findsOneWidget);
    await tester.tap(find.text('Connect Loyverse'));
    await tester.pumpAndSettle();
    expect(called,1);
    expect(opened?.host,'api.loyverse.com');
    expect(find.textContaining('Approve access on the Loyverse page'),findsOneWidget);
    expect(find.text('Open Loyverse'),findsOneWidget);
  });

  testWidgets('connected Loyverse never offers an additional connection',
    (tester) async {
    var attempts=0;
    await tester.pumpWidget(page(
      connectionStatus:'connected',
      start:()async{attempts++;return {};},
    ));
    await tester.pumpAndSettle();
    expect(find.text('Connected'),findsOneWidget);
    expect(find.text('Connect Loyverse'),findsNothing);
    expect(attempts,0);
    expect(find.textContaining('does not mean every sale'),findsOneWidget);
  });

  testWidgets('unknown status fails closed and does not start OAuth',
    (tester) async {
    await tester.pumpWidget(page(connectionStatus:'unknown'));
    await tester.pumpAndSettle();
    expect(find.text('Connect Loyverse'),findsNothing);
    expect(find.textContaining('could not check the connection'),findsOneWidget);
  });

  testWidgets('unrecognized authorization URL is never opened', (tester)async{
    var opened=false;
    await tester.pumpWidget(page(
      connectionStatus:'not_connected',
      start:()async=>{
        'success':true,
        'authorization_url':'https://example.org/oauth/authorize?state=test',
      },
      open:(_)async{opened=true;return true;},
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Connect Loyverse'));
    await tester.pumpAndSettle();
    expect(opened,isFalse);
    expect(find.textContaining('could not start'),findsOneWidget);
  });

  testWidgets('owners who do not know their system can upload a file',
    (tester) async {
    var uploads=0;
    await tester.pumpWidget(page(
      connectionStatus:'not_connected',
      upload:(){uploads++;},
    ));
    await tester.pumpAndSettle();
    expect(find.text('I am not sure'),findsOneWidget);
    expect(find.textContaining('Look at the name or logo'),findsOneWidget);
    await tester.ensureVisible(find.text('Upload expense file'));
    await tester.tap(find.text('Upload expense file'));
    await tester.pumpAndSettle();
    expect(uploads,1);
    expect(find.text('Advanced tools'),findsOneWidget);
  });

  testWidgets('small phones can see status and connect without overflow',
    (tester) async {
    tester.view.physicalSize=const Size(360,780);
    tester.view.devicePixelRatio=1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(page(connectionStatus:'not_connected'));
    await tester.pumpAndSettle();
    expect(find.text('Connect Loyverse'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
}
