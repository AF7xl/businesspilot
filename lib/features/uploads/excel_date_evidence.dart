import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

/// Evidence from the original XLSX package, not the normalized table.
/// Excel's stored serial and number format do not prove business intent:
/// ambiguous displayed month/day values still require owner confirmation.
class ExcelDateCellEvidence {
  const ExcelDateCellEvidence({
    required this.reference,
    required this.rawValue,
    required this.numberFormat,
    required this.sourceType,
  });

  final String reference;
  final String rawValue;
  final String numberFormat;
  final String sourceType;

  bool get hasAmbiguousMonthDayFormat {
    final format=numberFormat.toLowerCase().replaceAll(
      RegExp(r'"[^"]*"|\\.|\\[[^\\]]*\\'), '');
    final hasMonth=RegExp(r'm+').hasMatch(format);
    final hasDay=RegExp(r'd+').hasMatch(format);
    // Both MM/DD and DD/MM formats require source interpretation.
    return hasMonth&&hasDay;
  }
}

const _excelBuiltinFormats=<int,String>{
  14:'m/d/yy',15:'d-mmm-yy',16:'d-mmm',17:'mmm-yy',
  18:'h:mm AM/PM',19:'h:mm:ss AM/PM',20:'h:mm',21:'h:mm:ss',
  22:'m/d/yy h:mm',
};

/// Extract only date-cell metadata from a bounded, already ZIP-validated XLSX.
/// Never evaluate formulas or trust a style as proof of the correct date.
Map<String,ExcelDateCellEvidence> readExcelDateEvidence(
  List<int> bytes,int sheetIndex,
) {
  final archive=ZipDecoder().decodeBytes(bytes);
  final worksheet=archive.findFile('xl/worksheets/sheet$sheetIndex.xml');
  if(worksheet==null)return const {};
  final styles=archive.findFile('xl/styles.xml');
  final customFormats=<int,String>{};
  final styleIndexes=<int,int>{};
  if(styles!=null){
    final doc=XmlDocument.parse(utf8.decode(styles.content as List<int>));
    final custom=doc.findAllElements('numFmts');
    if(custom.isNotEmpty){
      for(final f in custom.first.findElements('numFmt')){
        final id=int.tryParse(f.getAttribute('numFmtId')??'');
        final value=f.getAttribute('formatCode');
        if(id!=null&&value!=null)customFormats[id]=value;
      }
    }
    final xfs=doc.findAllElements('cellXfs');
    if(xfs.isNotEmpty){
      var i=0;
      for(final item in xfs.first.findElements('xf')){
        styleIndexes[i++]=int.tryParse(item.getAttribute('numFmtId')??'')??0;
      }
    }
  }
  final doc=XmlDocument.parse(utf8.decode(worksheet.content as List<int>));
  final evidence=<String,ExcelDateCellEvidence>{};
  for(final cell in doc.findAllElements('c')){
    final ref=cell.getAttribute('r');
    if(ref==null || !RegExp(r'^[A-Z]{1,2}[0-9]{1,3}$').hasMatch(ref))continue;
    final row=int.tryParse(RegExp(r'[0-9]+$').firstMatch(ref)!.group(0)!);
    if(row==null||row<2||row>101)continue;
    final formatIndex=int.tryParse(cell.getAttribute('s')??'0')??0;
    final numFmtId=styleIndexes[formatIndex]??0;
    final format=customFormats[numFmtId]??_excelBuiltinFormats[numFmtId]??'';
    final type=cell.getAttribute('t')??'n';
    final value=cell.findElements('v');
    if(value.isEmpty)continue;
    final raw=value.first.innerText.trim();
    // Only date-like formatted cells or ISO-date typed cells are retained.
    if(type!='d' &&
       !(RegExp(r'[dmy]',caseSensitive:false).hasMatch(format) &&
         RegExp(r'[dm]',caseSensitive:false).hasMatch(format)))continue;
    evidence[ref]=ExcelDateCellEvidence(
      reference:ref,rawValue:raw,numberFormat:format,sourceType:type);
  }
  return evidence;
}
