import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

/// Reads ONLY the saved numeric results of VAT spreadsheet formulas.
/// No Excel formula is executed. Validation must still independently
/// reconcile net + VAT = gross, because saved Excel results can be stale.
Map<int,Map<int,String>> readVatFormulaCache(
  List<int> workbookBytes,int sheetNumber,
) {
  final archive=ZipDecoder().decodeBytes(workbookBytes);
  final file=archive.findFile('xl/worksheets/sheet$sheetNumber.xml');
  if(file==null)return const {};
  final bytes=file.content as List<int>;
  final document=XmlDocument.parse(utf8.decode(bytes));
  final result=<int,Map<int,String>>{};
  for(final cell in document.findAllElements('c')){
    final formula=cell.findElements('f');
    if(formula.isEmpty)continue;
    final ref=cell.getAttribute('r');
    if(ref==null)continue;
    final match=RegExp(r'^([A-Z]+)([0-9]+)$').firstMatch(ref);
    if(match==null)continue;
    var col=0;
    for(final ch in match.group(1)!.codeUnits){
      col=col*26+ch-64;
    }
    final row=int.parse(match.group(2)!)-1;
    col--;
    if(row<1||row>100||col<0||col>39)continue;
    final nodes=cell.findElements('v');
    if(nodes.isEmpty) {
      throw FormatException('A VAT formula in cell $ref has no saved result. '
        'Open the file in Excel, recalculate, save it, then upload again.');
    }
    final value=nodes.first.innerText.trim();
    final n=double.tryParse(value);
    if(n==null||!n.isFinite){
      throw FormatException('A VAT formula in $ref has no valid saved number.');
    }
    result.putIfAbsent(row,()=>{})[col]=value;
  }
  return result;
}
