import 'package:businesspilot/features/uploads/dataset_corrections_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main(){
  testWidgets('edit quarantined value, confirm and revalidate safely',
    (tester)async{
    var saves=0;
    List<Map<String,dynamic>> submitted=[];
    Map<String,dynamic> detail()=>{
      'success':true,'read_only':true,'database_writes':0,
      'no_financial_posting':true,
      'dataset_kind':'quotations',
      'column_names':['Quotation No','Amount','Status'],
      'column_roles':['identifier','money','status'],
      'rows':saves==0?[
        {'source_row':2,'status':'quarantined',
          'values':['Q1','12,34.00','Open']},
        {'source_row':3,'status':'reviewed',
          'values':['Q2','20.00','Accepted']},
      ]:[
        {'source_row':2,'status':'reviewed',
          'values':['Q1','1234.00','Open']},
        {'source_row':3,'status':'reviewed',
          'values':['Q2','20.00','Accepted']},
      ],
      'accepted_rows':saves==0?1:2,
      'quarantined_rows':saves==0?1:0,
      'current_corrections':saves==0?[]:submitted,
    };
    await tester.pumpWidget(MaterialApp(home:Scaffold(
      body:SingleChildScrollView(child:DatasetCorrectionsPanel(
        businessId:'business',reviewId:'review',
        loadDetail:(id)async=>detail(),
        saveCorrections:(id,edits)async{
          saves++;
          submitted=edits;
          return {'success':true,'no_financial_posting':true,
            'correction_id':'c1','accepted_rows':2,'quarantined_rows':0};
        },
      )),
    )));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 reviewed'),findsWidgets);
    expect(find.textContaining('Financial totals'),findsOneWidget);
    final cell=find.byKey(const ValueKey('review_cell_review_2_1'));
    await tester.ensureVisible(cell);
    await tester.enterText(cell,'1234.00');
    final action=find.text('Save and revalidate corrections');
    await tester.ensureVisible(action);
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(find.text('Save corrections?'),findsOneWidget);
    await tester.tap(find.text('Revalidate corrections'));
    await tester.pumpAndSettle();
    expect(saves,1);
    expect(submitted,contains(predicate<Map<String,dynamic>>((v)=>
      v['row']==2 && v['column']==1 && v['value']=='1234.00')));
    expect(find.textContaining('2 reviewed rows'),findsOneWidget);
    expect(find.textContaining('All rows passed'),findsOneWidget);
  });

  testWidgets('cannot see unverified review details', (tester)async{
    await tester.pumpWidget(MaterialApp(home:Scaffold(
      body:DatasetCorrectionsPanel(
        businessId:'business',reviewId:'review',
        loadDetail:(id)async=>{'success':true,'rows':[]},
      ),
    )));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not load row corrections'),findsOneWidget);
    expect(find.text('Save and revalidate corrections'),findsNothing);
  });
}
