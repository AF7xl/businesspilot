import 'dart:typed_data';

import 'package:spreadsheet_decoder/spreadsheet_decoder.dart';

import '../expenses/expense_csv.dart';

/// A selected worksheet is always treated as user-supplied, untrusted data.
/// Never infer whether a monetary column is sales, payments, profit or tax.
class UploadSheet {
  const UploadSheet(this.name,this.rows);
  final String name;
  final List<List<String>> rows;
}

class ParsedUpload {
  const ParsedUpload(this.filename,this.sheets);
  final String filename;
  final List<UploadSheet> sheets;
}

/// Unified CSV / XLSX intake. Existing expense validation and owner-authorized
/// atomic import remain the only routes that can write financial records.
ParsedUpload parseBusinessFile(String filename,List<int> bytes) {
  final name=filename.trim();
  final ext=name.toLowerCase().split('.').last;
  if(name.length>100){
    throw const FormatException('Please shorten the file name to 100 characters.');
  }
  if(!{'csv','xlsx'}.contains(ext)){
    throw const FormatException('Choose an Excel (.xlsx) or CSV (.csv) file.');
  }
  if(bytes.isEmpty||bytes.length>1024*1024){
    throw const FormatException('Choose a file smaller than 1 MB.');
  }
  if(ext=='csv'){
    final grid=readExpenseCsv(decodeExpenseCsv(bytes));
    for(final row in grid){
      for(final value in row){
        if(value.length>1000||value.trimLeft().startsWith('=')){
          throw const FormatException('A cell has too much text or a formula. Export plain values first.');
        }
      }
    }
    return ParsedUpload(name,[UploadSheet('CSV file',grid)]);
  }
  if(bytes.length<4 || bytes[0]!=0x50||bytes[1]!=0x4b){
    throw const FormatException('This does not look like a valid Excel file.');
  }
  final SpreadsheetDecoder workbook;
  try {
    workbook=SpreadsheetDecoder.decodeBytes(Uint8List.fromList(bytes));
  }catch(_){
    throw const FormatException('We could not read this Excel file. Save it as .xlsx and try again.');
  }
  if(workbook.tables.isEmpty||workbook.tables.length>15){
    throw const FormatException('Choose a workbook with 1 to 15 worksheets.');
  }
  final sheets=<UploadSheet>[];
  for(final entry in workbook.tables.entries){
    final raw=entry.value.rows;
    if(raw.isEmpty)continue;
    if(raw.length>101){
      throw FormatException('Worksheet "${entry.key}" has more than 100 expenses. Split it into smaller files.');
    }
    final rows=<List<String>>[];
    for(final source in raw){
      final converted=<String>[];
      for(final cell in source){
        final value=_displayCell(cell);
        if(value.length>1000){
          throw const FormatException('A cell contains too much text.');
        }
        // Formulas and calculated values are not reliable monetary evidence.
        if(value.trimLeft().startsWith('=')){
          throw const FormatException('This file contains formulas. Export calculated values before importing.');
        }
        converted.add(value);
      }
      if(converted.any((v)=>v.isNotEmpty))rows.add(converted);
    }
    if(rows.isEmpty)continue;
    final width=rows.first.length;
    if(width<3||width>40 || rows.first.any((x)=>x.trim().isEmpty)){
      throw FormatException('Worksheet "${entry.key}" needs 3 to 40 named columns.');
    }
    if(rows.first.map((x)=>x.toLowerCase().trim()).toSet().length!=width){
      throw FormatException('Worksheet "${entry.key}" has repeated column names.');
    }
    if(rows.any((r)=>r.length>width && r.skip(width).any((v)=>v.isNotEmpty))){
      throw FormatException('Worksheet "${entry.key}" has extra values outside its columns.');
    }
    final normalized=rows.map((r)=>List<String>.generate(
      width,(i)=>i<r.length?r[i]:'',growable:false)).toList(growable:false);
    if(normalized.length>1)sheets.add(UploadSheet(entry.key,normalized));
  }
  if(sheets.isEmpty){
    throw const FormatException('We could not find a worksheet with column names and expense rows.');
  }
  return ParsedUpload(name,sheets);
}

String _displayCell(Object? cell){
  if(cell==null)return '';
  if(cell is DateTime){
    return '${cell.year.toString().padLeft(4,'0')}-'
      '${cell.month.toString().padLeft(2,'0')}-'
      '${cell.day.toString().padLeft(2,'0')}';
  }
  if(cell is num){
    if(!cell.isFinite)throw const FormatException('A cell contains an invalid number.');
    if(cell==cell.roundToDouble())return cell.toInt().toString();
    return cell.toString();
  }
  if(cell is bool)return cell?'TRUE':'FALSE';
  return cell.toString().trim();
}
