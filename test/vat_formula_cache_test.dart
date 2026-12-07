import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:businesspilot/features/uploads/vat_formula_cache.dart';
import 'package:flutter_test/flutter_test.dart';

void main(){
  List<int> makeXlsx({bool cached=true}){
    final content='''<?xml version="1.0" encoding="UTF-8"?>
    <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
      <sheetData><row r="2">
        <c r="E2"><f>D2*5/100</f>${cached?'<v>6.3610000000000007</v>':''}</c>
        <c r="F2"><f>E2+D2</f><v>133.58099999999999</v></c>
      </row></sheetData>
    </worksheet>''';
    final data=utf8.encode(content);
    final archive=Archive()
      ..addFile(ArchiveFile('xl/worksheets/sheet1.xml',data.length,data));
    return ZipEncoder().encode(archive)!;
  }
  test('reads saved numeric VAT Excel formula values without execution',(){
    final cached=readVatFormulaCache(makeXlsx(),1);
    expect(cached[1]?[4],'6.3610000000000007');
    expect(cached[1]?[5],'133.58099999999999');
  });
  test('fails if Excel has not saved the formula result',(){
    expect(()=>readVatFormulaCache(makeXlsx(cached:false),1),
      throwsFormatException);
  });
}
