import 'package:businesspilot/features/uploads/vat_import.dart';
import 'package:flutter_test/flutter_test.dart';

void main(){
  const header=['DATE','EXPENSE','WHERE','INV AMT','VAT','TOT AMOUNT',
    'Column7','Column8'];
  final rows=<List<String>>[
    header,
    ['46063','PETROL','10695','127.22','6.361','133.581','',''],
    ['31/10/2026','CAR WASH','NAS VILLA','47.62','2.381','50.001','',''],
    ['2026-03-10','TOOLS','SUPREME','180','9','189','',''],
  ];

  test('recognizes users VAT sheet and handles Excel and dd/mm dates',(){
    expect(isVatWorkbook(rows),isTrue);
    final p=prepareVatExpenses(rows,worksheet:'Sheet1',
      currency:'AED',includeVatInExpense:true);
    expect(p.valid,isTrue);
    expect(p.rows.length,3);
    expect(p.rows.first['date'],'2026-02-10');
    expect(p.rows[1]['date'],'2026-10-31');
    expect(p.rows.first['vat_amount'],'6.3610');
    expect(p.rows.first['gross_amount'],'133.5810');
    expect(p.rows.first['amount'],'133.5810');
    expect(p.rows.first['external_id'],startsWith('VAT-'));
  });
  test('before-VAT basis keeps all amounts but changes expense value',(){
    final p=prepareVatExpenses(rows,worksheet:'Sheet1',
      currency:'AED',includeVatInExpense:false);
    expect(p.valid,isTrue);
    expect(p.rows.first['amount'],'127.2200');
    expect(p.rows.first['vat_amount'],'6.3610');
    expect(p.rows.first['gross_amount'],'133.5810');
  });
  test('reupload ID is stable; edited monetary amount keeps same ID',(){
    final a=prepareVatExpenses(rows,worksheet:'Sheet1',
      currency:'AED',includeVatInExpense:true);
    final edited=rows.map((r)=>List<String>.of(r)).toList();
    edited[1][3]='130';
    edited[1][5]='136.361';
    final b=prepareVatExpenses(edited,worksheet:'Sheet1',
      currency:'AED',includeVatInExpense:true);
    expect(a.rows.first['external_id'],b.rows.first['external_id']);
  });
  test('a mismatched VAT total blocks the entire import',(){
    final bad=rows.map((r)=>List<String>.of(r)).toList();
    bad[2][5]='99';
    final p=prepareVatExpenses(bad,worksheet:'Sheet1',
      currency:'AED',includeVatInExpense:true);
    expect(p.valid,isFalse);
    expect(p.rows,isEmpty);
    expect(p.errors.single,contains('Row 3'));
  });
  test('an unusual date is suggested but never silently approved',(){
    final file=rows.map((r)=>List<String>.of(r)).toList();
    file[2][0]='10/102026';
    final first=prepareVatExpenses(file,worksheet:'Sheet1',
      currency:'AED',includeVatInExpense:true);
    expect(first.valid,isFalse);
    expect(first.dateSuggestions[3],'10/10/2026');
    expect(first.rows,isEmpty);
    final reviewed=prepareVatExpenses(file,worksheet:'Sheet1',
      currency:'AED',includeVatInExpense:true,
      dateOverrides:{3:'10/10/2026'});
    expect(reviewed.valid,isTrue);
    expect(reviewed.rows[1]['date'],'2026-10-10');
  });
  test('impossible normalized date cannot pass validation',(){
    final file=rows.map((r)=>List<String>.of(r)).toList();
    file[2][0]='2026-02-30';
    final result=prepareVatExpenses(file,worksheet:'Sheet1',
      currency:'AED',includeVatInExpense:true);
    expect(result.valid,isFalse);
  });

  test('Excel float tails normalize only within insignificant tolerance',(){
    final sheet=<List<String>>[
      header,
      ['2026-02-10','PETROL','Station','174.049',
        '5.952499999999997','180.00150000000002','',''],
    ];
    final result=prepareVatExpenses(sheet,worksheet:'Sheet1',
      currency:'AED',includeVatInExpense:true);
    expect(result.valid,isTrue);
    expect(result.rows.single['vat_amount'],'5.9525');
    expect(result.rows.single['gross_amount'],'180.0015');
    expect(result.rows.single['net_amount'],'174.0490');
    // This is still an ordinary VAT import; sources remain separate.
    expect(result.rows.length,1);
  });

  test('genuine extra precision is rejected even if VAT totals match',(){
    final sheet=<List<String>>[
      header,
      ['2026-02-10','PETROL','Station','174.049',
        '5.95251','180.00151','',''],
    ];
    final result=prepareVatExpenses(sheet,worksheet:'Sheet1',
      currency:'AED',includeVatInExpense:true);
    expect(result.valid,isFalse);
    expect(result.rows,isEmpty);
    expect(result.errors.first,contains('precision'));
  });

  test('ISO timestamp suggestion requires explicit confirmation',(){
    final sheet=<List<String>>[
      header,
      ['2026-02-10T00:18:48.000','PETROL','Station','174.049',
        '5.952499999999997','180.00150000000002','',''],
    ];
    final pending=prepareVatExpenses(sheet,worksheet:'Sheet1',
      currency:'AED',includeVatInExpense:true);
    expect(pending.valid,isFalse);
    expect(pending.dateSuggestions[2],'2026-02-10');
    final accepted=prepareVatExpenses(sheet,worksheet:'Sheet1',
      currency:'AED',includeVatInExpense:true,
      dateOverrides:{2:'2026-02-10'});
    expect(accepted.valid,isTrue);
    expect(accepted.rows.single['date'],'2026-02-10');
    expect(suggestVatDateCorrection('2026-02-10T25:18:48.000'),isNull);
  });

  test('unrecognized VAT dates expose original text and require manual approval',(){
    final file=<List<String>>[
      header,
      ['unrecognized-date','PETROL','Station','100','5','105','',''],
      ['not a date','PARKING','Office','20','1','21','',''],
    ];
    final pending=prepareVatExpenses(file,worksheet:'Sheet1',
      currency:'AED',includeVatInExpense:false);
    expect(pending.valid,isFalse);
    expect(pending.dateSuggestions,isEmpty);
    expect(pending.dateErrors,{2:'unrecognized-date',3:'not a date'});
    expect(isValidVatDateOverride('2026-02-10'),isTrue);
    expect(isValidVatDateOverride('2026-02-30'),isFalse);
    expect(isValidVatDateOverride('not a date'),isFalse);
    final approved=prepareVatExpenses(file,worksheet:'Sheet1',
      currency:'AED',includeVatInExpense:false,
      dateOverrides:{2:'2026-02-10',3:'2026-02-11'});
    expect(approved.valid,isTrue);
    expect(approved.rows.length,2);
    expect(file[1][0],'unrecognized-date');
  });

  test('currency must be confirmed before the import',(){
    final p=prepareVatExpenses(rows,worksheet:'Sheet1',
      currency:'',includeVatInExpense:true);
    expect(p.valid,isFalse);
  });
}
