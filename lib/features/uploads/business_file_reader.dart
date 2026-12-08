import 'dart:typed_data';

import 'package:spreadsheet_decoder/spreadsheet_decoder.dart';

import '../expenses/expense_csv.dart';
import 'vat_import.dart';
import 'vat_formula_cache.dart';
import 'excel_date_evidence.dart';

/// A selected worksheet is always treated as user-supplied, untrusted data.
/// Never infer whether a monetary column is sales, payments, profit or tax.
class UploadSheet {
  const UploadSheet(this.name,this.rows,{
    this.dateEvidence=const {},
  });
  final String name;
  final List<List<String>> rows;
  /// Exact XLSX cell provenance. Never reinterpret the source automatically.
  final Map<String,ExcelDateCellEvidence> dateEvidence;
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
  _guardXlsxZip(bytes);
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
  var sheetIndex=0;
  for(final entry in workbook.tables.entries){
    sheetIndex++;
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
    if(isVatWorkbook(normalized)){
      // Only VAT-specific uploads may read saved numeric formula results.
      // Dates and financial totals still need explicit reconciliation.
      final cached=readVatFormulaCache(bytes,sheetIndex);
      for(final item in cached.entries){
        final row=item.key;
        if(row>=normalized.length)continue;
        for(final cell in item.value.entries){
          if(cell.key<width)normalized[row][cell.key]=cell.value;
        }
      }
    }
    for(final row in normalized){
      for(final value in row){
        if(value.trimLeft().startsWith('=')){
          throw const FormatException('A formula has no verified saved value. '
            'Open the Excel file, recalculate it and save before importing.');
        }
      }
    }
    if(normalized.length>1){
      final dateEvidence=isVatWorkbook(normalized)
        ?readExcelDateEvidence(bytes,sheetIndex)
        :<String,ExcelDateCellEvidence>{};
      sheets.add(UploadSheet(entry.key,normalized,dateEvidence:dateEvidence));
    }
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

/// Reject highly compressed/oversized Excel packages before the parser
/// expands ZIP contents. Uses only central-directory metadata, not extraction.
void _guardXlsxZip(List<int> bytes) {
  int u16(int i)=>bytes[i] | (bytes[i+1]<<8);
  int u32(int i)=>u16(i) | (u16(i+2)<<16);
  final minOffset=bytes.length>65557?bytes.length-65557:0;
  int? end;
  for(var i=bytes.length-22;i>=minOffset;i--){
    if(bytes[i]==0x50 && bytes[i+1]==0x4b &&
      bytes[i+2]==0x05 && bytes[i+3]==0x06){
      end=i;
      break;
    }
  }
  if(end==null||end+22>bytes.length){
    throw const FormatException('This Excel file is incomplete or damaged.');
  }
  final count=u16(end+10);
  final directorySize=u32(end+12);
  final directoryStart=u32(end+16);
  if(count==0||count>100||directoryStart<0||directorySize>bytes.length||
    directoryStart+directorySize>end){
    throw const FormatException('This Excel file is too complex or damaged.');
  }
  var current=directoryStart;
  var total=0;
  for(var i=0;i<count;i++){
    if(current+46>bytes.length ||
      bytes[current]!=0x50||bytes[current+1]!=0x4b||
      bytes[current+2]!=0x01||bytes[current+3]!=0x02){
      throw const FormatException('This Excel file has an invalid ZIP directory.');
    }
    final flags=u16(current+8);
    final compressed=u32(current+20);
    final expanded=u32(current+24);
    final nameLength=u16(current+28);
    final extraLength=u16(current+30);
    final commentLength=u16(current+32);
    if((flags&1)!=0||expanded==0xffffffff||compressed==0xffffffff||
      expanded>8*1024*1024||compressed>1024*1024){
      throw const FormatException('This Excel file is protected or too large to open safely.');
    }
    total+=expanded;
    if(total>8*1024*1024){
      throw const FormatException('This Excel file contains too much data.');
    }
    current+=46+nameLength+extraLength+commentLength;
  }
  if(current!=directoryStart+directorySize){
    throw const FormatException('This Excel file has unexpected ZIP content.');
  }
}
