import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'expense_csv.dart';
import 'expense_findings.dart';

class ExpenseFile {
  const ExpenseFile(this.name,this.bytes);
  final String name;
  final List<int> bytes;
}

/// Optional dependencies permit widget tests without a real backend.
class ExpenseInsightsPage extends StatefulWidget {
  const ExpenseInsightsPage({
    super.key,required this.businessId,
    this.insightsLoader,this.fileSelector,this.importer,
  });
  final String businessId;
  final Future<Map<String,dynamic>> Function()? insightsLoader;
  final Future<ExpenseFile?> Function()? fileSelector;
  final Future<Map<String,dynamic>> Function(String batchId,String filename,
    List<Map<String,String>> rows)? importer;

  @override
  State<ExpenseInsightsPage> createState() => _ExpenseInsightsPageState();
}

class _ExpenseInsightsPageState extends State<ExpenseInsightsPage> {
  bool _working = false, _loading = false;
  String? _error, _notice, _filename, _batchId;
  List<List<String>>? _grid;
  Map<String,int?> _mapping = {};
  ExpenseCsvValidation? _validation;
  Map<String,dynamic>? _insights;

  @override
  void initState() { super.initState(); _refresh(); }

  @override
  void didUpdateWidget(covariant ExpenseInsightsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.businessId != widget.businessId) {
      _grid=null; _mapping={}; _validation=null; _batchId=null;
      _refresh();
    }
  }

  String _newUuid() {
    final r=Random.secure();
    final b=List<int>.generate(16,(_)=>r.nextInt(256));
    b[6]=(b[6]&0x0f)|0x40;
    b[8]=(b[8]&0x3f)|0x80;
    final h=b.map((v)=>v.toRadixString(16).padLeft(2,'0')).join();
    return '${h.substring(0,8)}-${h.substring(8,12)}-${h.substring(12,16)}-${h.substring(16,20)}-${h.substring(20)}';
  }

  Future<void> _refresh({bool preserveMessage=false}) async {
    if (widget.businessId.isEmpty) return;
    setState(() { _loading=true; if (!preserveMessage) _error=null; });
    try {
      final dynamic raw;
      if (widget.insightsLoader != null) {
        raw=await widget.insightsLoader!();
      } else {
        final client=Supabase.instance.client;
        if (client.auth.currentSession==null) throw StateError('Sign in again.');
        raw=await client.rpc('get_business_expense_insights',
          params:{'p_business_id':widget.businessId});
      }
      if (raw is! Map || raw['success']!=true ||
        raw['read_only']!=true || raw['database_writes']!=0 ||
        raw['currency_totals'] is! List ||
        raw['categories'] is! List || raw['months'] is! List ||
        raw['recent_imports'] is! List) {
        throw const FormatException('Analytics response failed validation.');
      }
      if (!mounted) return;
      setState(()=>_insights=Map<String,dynamic>.from(raw));
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _insights=null;
        _error='Could not load expense insights. Check your staging login and permissions.';
      });
    } finally { if (mounted) setState(()=>_loading=false); }
  }

  Future<void> _pick() async {
    if (_working) return;
    setState(() { _error=null; _notice=null; });
    try {
      ExpenseFile? file;
      if (widget.fileSelector != null) {
        file=await widget.fileSelector!();
      } else {
        final result=await FilePicker.pickFiles(
          type:FileType.custom,allowedExtensions:['csv'],
          withData:true,allowMultiple:false);
        if (result!=null && result.files.isNotEmpty) {
          final item=result.files.single;
          if (item.bytes!=null) file=ExpenseFile(item.name,item.bytes!);
        }
      }
      if (file==null) return;
      if (file.bytes.isEmpty || file.bytes.length>1024*1024) {
        throw const FormatException('Choose a nonempty UTF-8 CSV smaller than 1 MB.');
      }
      final grid=readExpenseCsv(decodeExpenseCsv(file.bytes));
      if (!mounted) return;
      setState(() {
        _filename=file!.name;
        _grid=grid;
        _mapping=autoMapExpenseHeaders(grid.first);
        _batchId=_newUuid();
        _validation=null;
        _notice='File loaded locally. Confirm column mapping and validate before importing.';
      });
      _validate();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _grid=null;_mapping={};_validation=null;_batchId=null;
        _error=e is FormatException?e.message:'Unable to open this CSV.';
      });
    }
  }

  void _validate() {
    final grid=_grid;
    if (grid==null) return;
    setState(() {
      _validation=validateExpenseCsv(grid,_mapping);
      _error=null;
      _notice=null;
    });
  }

  Future<void> _import() async {
    final validation=_validation;
    final batchId=_batchId;
    final filename=_filename;
    if (_working || validation==null || !validation.valid ||
      batchId==null || filename==null) {
      return;
    }
    final confirm=await showDialog<bool>(
      context:context,
      builder:(ctx)=>AlertDialog(
        title:const Text('Import verified expense records?'),
        content:Text(
          'Import ${validation.rows.length} expenses into this business. '
          'Exact repeat IDs are skipped; conflicting records are rejected. '
          'This affects expense reporting, not POS sales. '
          'All rows in this file are imported atomically.'),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(ctx,false),
            child:const Text('Cancel')),
          FilledButton(onPressed:()=>Navigator.pop(ctx,true),
            child:const Text('Confirm import')),
        ],
      ));
    if (confirm!=true || !mounted) return;
    setState(() { _working=true; _error=null;_notice=null; });
    try {
      final dynamic result;
      if(widget.importer != null) {
        result=await widget.importer!(batchId,filename,validation.rows);
      } else {
        final client=Supabase.instance.client;
        if (client.auth.currentSession==null) throw StateError('Sign in again.');
        result=await client.rpc('import_business_expenses',params:{
          'p_business_id':widget.businessId,
          'p_batch_id':batchId,
          'p_file_name':filename,
          'p_rows':validation.rows,
        });
      }
      if (result is! Map || result['success']!=true ||
          result['batch_id']!=batchId ||
          result['submitted']!=validation.rows.length ||
          result['imported'] is! num || result['skipped'] is! num) {
        throw const FormatException('Import result is uncertain.');
      }
      if (!mounted) return;
      setState(() {
        _notice='Imported ${result['imported']} new expense(s); '
          '${result['skipped']} already existed. '
          'Refresh insights to see the verified totals.';
        _grid=null;_mapping={};_validation=null;_batchId=null;_filename=null;
      });
      await _refresh();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error='Import was rejected or its result is uncertain. '
          'Refresh insights and import history before retrying. '
          'Do not replace existing IDs with different amounts.';
      });
      await _refresh(preserveMessage:true);
    } finally { if (mounted) setState(()=>_working=false); }
  }

  Widget _preview() {
    final grid=_grid;
    if (grid==null) return const SizedBox.shrink();
    final validation=_validation;
    return Card(child:Padding(
      padding:const EdgeInsets.all(16),
      child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('File: ${_filename ?? ''} · ${grid.length-1} expense rows',
          style:Theme.of(context).textTheme.titleMedium),
        const SizedBox(height:8),
        const Text('Map your columns. Required: ID, Date (YYYY-MM-DD), '
          'Amount (positive, decimal point), Currency (AED/USD/INR), Category.'),
        const SizedBox(height:10),
        Wrap(spacing:12,runSpacing:12,children:[
          for(final field in expenseFields)
            SizedBox(width:210,child:DropdownButtonFormField<int>(
              key:ValueKey('map_$field'),
              value:_mapping[field],
              isExpanded:true,
              decoration:InputDecoration(
                labelText:'${field.replaceAll('_',' ')}${requiredExpenseFields.contains(field)?' *':''}',
                border:const OutlineInputBorder()),
              items:[
                const DropdownMenuItem<int>(value:-1,child:Text('Not mapped')),
                for(var i=0;i<grid.first.length;i++)
                  DropdownMenuItem<int>(value:i,child:Text(grid.first[i],
                    overflow:TextOverflow.ellipsis)),
              ],
              onChanged:_working?null:(value){
                setState(() {
                  _mapping[field]=value==-1?null:value;
                  _validation=null;
                });
              },
            )),
        ]),
        const SizedBox(height:12),
        OutlinedButton.icon(onPressed:_working?null:_validate,
          icon:const Icon(Icons.fact_check_outlined),
          label:const Text('Validate all rows')),
        if (validation!=null) ...[
          const SizedBox(height:12),
          Text(validation.valid
            ? 'All ${validation.rows.length} rows are valid.'
            : 'Validation failed. No records will be imported.',
            style:TextStyle(color:validation.valid?Colors.green:Colors.red)),
          for(final error in validation.errors.take(10))
            Text(error,style:const TextStyle(color:Colors.redAccent)),
          if(validation.valid) ...[
            const SizedBox(height:10),
            const Text('Sample normalized records (first five):'),
            for(final row in validation.rows.take(5))
              Text('${row['date']} · ${row['external_id']} · '
                '${row['currency']} ${row['amount']} · ${row['category']}'),
            const SizedBox(height:12),
            FilledButton.icon(onPressed:_working?null:_import,
              icon:const Icon(Icons.upload_file),
              label:const Text('Import all validated expenses')),
          ]
        ],
      ]),
    ));
  }

  Widget _insightCard(String title,String detail) => Card(
    child:Padding(padding:const EdgeInsets.all(14),
      child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(title,style:const TextStyle(fontWeight:FontWeight.w600)),
        const SizedBox(height:6),
        Text(detail,style:Theme.of(context).textTheme.titleMedium),
      ])));

  Widget _analytics() {
    final data=_insights;
    if (data==null) return const SizedBox.shrink();
    final currencies=(data['currency_totals'] as List);
    final categories=(data['categories'] as List);
    final months=(data['months'] as List);
    final history=(data['recent_imports'] as List);
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      const SizedBox(height:16),
      Text('Expense insights',style:Theme.of(context).textTheme.headlineSmall),
      const Text('Based on all imported expenses. These are recorded costs, '
        'not net profit. Currencies are never combined.'),
      const SizedBox(height:8),
      Text('Expense records: ${data['expense_count']}'),
      if(currencies.isEmpty)
        const Text('No expenses imported. Upload a CSV to see insights.')
      else ...[
        Wrap(spacing:8,runSpacing:8,children:[
          for(final item in currencies)
            _insightCard('${item['currency']} · ${item['count']} expenses',
              '${item['total']} ${item['currency']}'),
        ]),
        const SizedBox(height:14),
        Text('What your expense data suggests',
          style:Theme.of(context).textTheme.titleLarge),
        for(final finding in deriveExpenseFindings(data))
          Card(child:ListTile(
            leading:const Icon(Icons.lightbulb_outline),
            title:Text(finding.heading),
            subtitle:Text(finding.explanation),
          )),
        const SizedBox(height:14),
        Text('Cost by category',style:Theme.of(context).textTheme.titleLarge),
        for(final item in categories.take(25))
          ListTile(dense:true,title:Text('${item['category']}'),
            subtitle:Text('${item['currency']} · ${item['count']} records'),
            trailing:Text('${item['total']}')),
        const SizedBox(height:14),
        Text('Monthly expense trend',style:Theme.of(context).textTheme.titleLarge),
        for(final item in months.take(36))
          ListTile(dense:true,title:Text('${item['month']}'),
            subtitle:Text('${item['currency']}'),
            trailing:Text('${item['total']}')),
        const Text('Compare the same currency and similar periods. '
          'A rising cost is a signal for investigation, not proof of waste.'),
      ],
      const SizedBox(height:16),
      Text('Recent imports',style:Theme.of(context).textTheme.titleLarge),
      if(history.isEmpty) const Text('No import history yet.')
      else for(final item in history)
        ListTile(dense:true,title:Text('${item['file_name']}'),
          subtitle:Text('${item['created_at']}'),
          trailing:Text('+${item['imported']} · ${item['skipped']} skipped')),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('Expense data & insights',style:Theme.of(context).textTheme.headlineMedium),
      const SizedBox(height:8),
      const Text('For shops, service providers, contractors and other businesses. '
        'Upload UTF-8 CSV with up to 100 rows. No automatic financial decisions.'),
      const SizedBox(height:12),
      Wrap(spacing:10,runSpacing:8,children:[
        FilledButton.icon(onPressed:_working?null:_pick,
          icon:const Icon(Icons.file_upload_outlined),
          label:const Text('Choose expense CSV')),
        OutlinedButton.icon(onPressed:_working||_loading?null:_refresh,
          icon:const Icon(Icons.refresh),label:const Text('Refresh insights')),
      ]),
      if(_loading || _working) const LinearProgressIndicator(),
      if(_error!=null) Padding(padding:const EdgeInsets.all(8),
        child:Text(_error!,style:const TextStyle(color:Colors.redAccent))),
      if(_notice!=null) Padding(padding:const EdgeInsets.all(8),
        child:Text(_notice!)),
      const SizedBox(height:12),
      _preview(),
      _analytics(),
    ]);
  }
}
