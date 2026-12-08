import 'package:businesspilot/features/uploads/safe_dataset_insights.dart';
import 'package:flutter_test/flutter_test.dart';

void main(){
  test('quotations provide status counts, never monetary totals',(){
    final a=SafeDatasetInsights.fromDetail({
      'dataset_kind':'quotations',
      'column_roles':['identifier','money','status'],
      'rows':[
        {'status':'reviewed','values':['Q1','1500','Accepted']},
        {'status':'reviewed','values':['Q2','2000','Open']},
        {'status':'quarantined','values':['Q3','3000','Open']},
      ],
    });
    expect(a.reviewedCount,2);
    expect(a.quarantinedCount,1);
    expect(a.breakdown,{'Accepted':1,'Open':1});
    expect(a.breakdownLabel,'status');
  });

  test('inventory category counts exclude invalid and duplicate rows',(){
    final a=SafeDatasetInsights.fromDetail({
      'dataset_kind':'inventory',
      'column_roles':['identifier','product','quantity'],
      'rows':[
        {'status':'reviewed','values':['1','Chair','5']},
        {'status':'reviewed','values':['2','Desk','3']},
        {'status':'reviewed','values':['3','Chair','1']},
        {'status':'quarantined','values':['3','Chair','1']},
      ],
    });
    expect(a.breakdown,{'Chair':2,'Desk':1});
  });

  test('unknown records only show safe counts',(){
    final a=SafeDatasetInsights.fromDetail({
      'dataset_kind':'unknown',
      'column_roles':['unknown','money','status'],
      'rows':[{'status':'reviewed','values':['X','100','Open']}],
    });
    expect(a.breakdown,isEmpty);
    expect(a.reviewedCount,1);
  });

  test('untrusted malformed row does not produce insights',(){
    expect(()=>SafeDatasetInsights.fromDetail({
      'dataset_kind':'sales',
      'column_roles':['money'],
      'rows':[{'status':'approved','values':['100']}],
    }),throwsFormatException);
  });
}
