import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:businesspilot/features/uploads/excel_date_evidence.dart';
import 'package:flutter_test/flutter_test.dart';

void main(){
  test('original XLSX date serial and format remain available',(){
    const styles='''<?xml version="1.0" encoding="UTF-8"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
<numFmts count="1"><numFmt numFmtId="164" formatCode="dd/mm/yyyy"/></numFmts>
<cellXfs count="2"><xf numFmtId="0"/><xf numFmtId="164"/></cellXfs>
</styleSheet>''';
    const sheet='''<?xml version="1.0" encoding="UTF-8"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
<sheetData><row r="2"><c r="A2" s="1" t="n"><v>46300</v></c>
<c r="B2" s="0" t="n"><v>100</v></c></row></sheetData></worksheet>''';
    final archive=Archive();
    for(final entry in <String,String>{
      'xl/styles.xml':styles,
      'xl/worksheets/sheet1.xml':sheet,
    }.entries){
      final bytes=utf8.encode(entry.value);
      archive.addFile(ArchiveFile(entry.key,bytes.length,bytes));
    }
    final bytes=ZipEncoder().encode(archive)!;
    final evidence=readExcelDateEvidence(bytes,1);
    expect(evidence.keys,['A2']);
    expect(evidence['A2']!.rawValue,'46300');
    expect(evidence['A2']!.numberFormat,'dd/mm/yyyy');
    expect(evidence['A2']!.sourceType,'n');
    expect(evidence['A2']!.hasAmbiguousMonthDayFormat,isTrue);
    expect(evidence.containsKey('B2'),isFalse);
  });

  test('no worksheet evidence returns empty instead of guessing',(){
    final archive=Archive();
    final bytes=ZipEncoder().encode(archive)!;
    expect(readExcelDateEvidence(bytes,3),isEmpty);
  });
}
