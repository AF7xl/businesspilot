import 'dart:convert';
import 'dart:io';

import 'package:businesspilot/core/theme/app_theme.dart';
import 'package:businesspilot/features/uploads/general_data_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main(){
  final sample=base64Decode(
    File('test/fixtures/expense_2_sheets.xlsx.base64').readAsStringSync().trim());

  Map<String,dynamic> snapshot(List<Map<String,dynamic>> saved)=> {
    'success':true,'read_only':true,'database_writes':0,
    'datasets':saved,
  };
  Map<String,dynamic> dataset()=>{
    'id':'11111111-1111-4111-8111-111111111111',
    'file_name':'my-data.xlsx',
    'sheet_name':'Expenses',
    'row_count':1,
    'column_names':['Expense ID','Expense Date','Cost','Currency Code','Expense Category'],
    'column_profile':[
      {'column':'Expense ID','filled_rows':1,'missing_rows':0},
    ],
    'sample':[['E-X1','2026-12-01','100','AED','Materials']],
  };

  testWidgets('file preview, cancel, final save, history and deletion',
    (tester)async{
    var saves=0,deletes=0;
    final entries=<Map<String,dynamic>>[];
    await tester.pumpWidget(MaterialApp(theme:AppTheme.light,
      home:Scaffold(body:SingleChildScrollView(
        child:GeneralDataPage(
          businessId:'22222222-2222-4222-8222-222222222222',
          picker:()async=>(name:'my-data.xlsx',bytes:sample),
          list:()async=>snapshot(entries),
          save:(file,sheet,columns,rows)async{
            saves++;
            expect(sheet,'Expenses');
            expect(rows.length,1);
            entries.add(dataset());
            return {
              'success':true,'already_saved':false,
              'dataset_id':'11111111-1111-4111-8111-111111111111',
              'row_count':1,
            };
          },
          delete:(id)async{
            deletes++;
            entries.clear();
            return {'success':true,'deleted':true};
          },
        ),
      )),
    ));
    await tester.pumpAndSettle();
    expect(find.text('No other files saved yet.'),findsOneWidget);

    await tester.tap(find.text('Choose CSV or Excel'));
    await tester.pumpAndSettle();
    expect(find.text('Review Your Data'),findsOneWidget);
    expect(find.text('Save original data (not cleaned)'),findsOneWidget);

    await tester.ensureVisible(find.text('Save original data (not cleaned)'));
    await tester.tap(find.text('Save original data (not cleaned)'));
    await tester.pumpAndSettle();
    expect(find.text('Save this data?'),findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(saves,0);

    await tester.ensureVisible(find.text('Save original data (not cleaned)'));
    await tester.tap(find.text('Save original data (not cleaned)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save data'));
    await tester.pumpAndSettle();
    expect(saves,1);
    expect(find.text('my-data.xlsx'),findsOneWidget);
    expect(find.textContaining('ready for review'),findsOneWidget);

    await tester.ensureVisible(find.byTooltip('Delete uploaded data'));
    await tester.tap(find.byTooltip('Delete uploaded data'));
    await tester.pumpAndSettle();
    expect(find.text('Delete this uploaded file?'),findsOneWidget);
    await tester.tap(find.text('Keep file'));
    await tester.pumpAndSettle();
    expect(deletes,0);

    await tester.ensureVisible(find.byTooltip('Delete uploaded data'));
    await tester.tap(find.byTooltip('Delete uploaded data'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete file'));
    await tester.pumpAndSettle();
    expect(deletes,1);
    expect(find.text('No other files saved yet.'),findsOneWidget);
  });

  testWidgets('other-data import fits narrow phones', (tester)async{
    tester.view.physicalSize=const Size(360,800);
    tester.view.devicePixelRatio=1;
    addTearDown((){
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(MaterialApp(theme:AppTheme.light,
      home:Scaffold(body:SingleChildScrollView(
        child:Padding(
          padding:const EdgeInsets.all(12),
          child:GeneralDataPage(
            businessId:'22222222-2222-4222-8222-222222222222',
            picker:()async=>(name:'small.xlsx',bytes:sample),
            list:()async=>snapshot([]),
          ),
        ),
      )),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Explore Other Business Data'),findsOneWidget);
    expect(tester.takeException(),isNull);
    await tester.tap(find.text('Choose CSV or Excel'));
    await tester.pumpAndSettle();
    expect(find.text('Review Your Data'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });

  testWidgets('invalid Excel is rejected before any backend save',
    (tester)async{
    var calls=0;
    await tester.pumpWidget(MaterialApp(theme:AppTheme.light,
      home:Scaffold(body:SingleChildScrollView(
        child:GeneralDataPage(
          businessId:'22222222-2222-4222-8222-222222222222',
          picker:()async=>(name:'broken.xlsx',bytes:[80,75,1,2,3]),
          list:()async=>snapshot([]),
          save:(a,b,c,d)async{calls++;return {};},
        ),
      )),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose CSV or Excel'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Excel file'),findsOneWidget);
    expect(find.text('Save original data (not cleaned)'),findsNothing);
    expect(calls,0);
  });
}
