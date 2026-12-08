import 'dart:convert';
import 'dart:io';

import 'package:businesspilot/core/theme/app_theme.dart';
import 'package:businesspilot/features/uploads/general_data_page.dart';
import 'package:businesspilot/features/uploads/universal_data_assessment.dart';
import 'package:businesspilot/features/uploads/universal_data_mapping.dart';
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

  testWidgets('confirmed mapping writes a separate review of the original data',
    (tester)async{
    var stored=0,reviewed=0;
    List<DataRole>? receivedRoles;
    DatasetKind? receivedKind;
    await tester.pumpWidget(MaterialApp(theme:AppTheme.light,
      home:Scaffold(body:SingleChildScrollView(
        child:GeneralDataPage(
          businessId:'22222222-2222-4222-8222-222222222222',
          picker:()async=>(name:'expenses.csv',
            bytes:utf8.encode('Expense ID,Expense Amount,Expense Category\n'
              'E001,12.50,Travel')),
          list:()async=>snapshot([]),
          reviewList:()async=> {
            'success':true,'read_only':true,'database_writes':0,
            'reviews':reviewed==0?[]:[{
              'id':'11111111-1111-4111-8111-111111111111',
              'dataset_kind':'expenses','file_name':'expenses.csv',
              'accepted_rows':1,'quarantined_rows':0,'duplicate_rows':0,
            }],
          },
          save:(file,sheet,headers,rows)async{
            stored++;
            expect(rows.single,['E001','12.50','Travel']);
            return {'success':true,'already_saved':false,
              'dataset_id':'11111111-1111-4111-8111-111111111111',
              'row_count':1};
          },
          review:(id,kind,decimal,roles)async{
            reviewed++;
            receivedRoles=roles;receivedKind=kind;
            expect(decimal,DecimalConvention.dot);
            expect(id,'11111111-1111-4111-8111-111111111111');
            return {'success':true,'already_reviewed':false,
              'review_id':'22222222-2222-4222-8222-222222222222',
              'accepted_rows':1,'quarantined_rows':0,'duplicate_rows':0};
          },
        ),
      )),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose CSV or Excel'));
    await tester.pumpAndSettle();
    final selector=find.byKey(const ValueKey('dataset_kind_CSV file'));
    await tester.ensureVisible(selector);
    await tester.tap(selector);
    await tester.pumpAndSettle();
    await tester.tap(find.text('expenses').last);
    await tester.pumpAndSettle();
    final save=find.text('Save original data (not cleaned)');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save data'));
    await tester.pumpAndSettle();
    expect(stored,1);
    expect(reviewed,1);
    expect(receivedKind,DatasetKind.expenses);
    expect(receivedRoles,[DataRole.unknown,DataRole.money,DataRole.unknown]);
    expect(find.textContaining('Mapped review saved'),findsOneWidget);
    expect(find.text('Reviewed Datasets'),findsOneWidget);
  });

  testWidgets('review RPC failure never hides original saved uploads',
    (tester)async{
    await tester.pumpWidget(MaterialApp(theme:AppTheme.light,
      home:Scaffold(body:SingleChildScrollView(
        child:GeneralDataPage(
          businessId:'22222222-2222-4222-8222-222222222222',
          list:()async=>snapshot([dataset()]),
          reviewList:()async=>throw StateError('RPC unavailable'),
        ),
      )),
    ));
    await tester.pumpAndSettle();
    expect(find.text('my-data.xlsx'),findsOneWidget);
    expect(find.textContaining('review history is not available'),
      findsOneWidget);
    expect(find.text('Saved Data Files'),findsOneWidget);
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
