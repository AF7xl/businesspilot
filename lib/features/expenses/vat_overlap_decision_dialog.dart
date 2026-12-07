import 'package:flutter/material.dart';

class VatOverlapDecision {
  const VatOverlapDecision(this.decision,this.reason,this.evidenceReference);
  final String decision;
  final String reason;
  final String? evidenceReference;
}

Future<VatOverlapDecision?> showVatOverlapDecisionDialog(
  BuildContext context,{
  required int sourceRow,
  required int matchingRow,
  required Map<String,String> source,
  required Map<String,String> matching,
}) => showDialog<VatOverlapDecision>(
  context:context,
  builder:(_)=>_VatOverlapDecisionDialog(
    sourceRow:sourceRow,matchingRow:matchingRow,
    source:source,matching:matching),
);

class _VatOverlapDecisionDialog extends StatefulWidget {
  const _VatOverlapDecisionDialog({
    required this.sourceRow,required this.matchingRow,
    required this.source,required this.matching,
  });
  final int sourceRow,matchingRow;
  final Map<String,String> source,matching;
  @override
  State<_VatOverlapDecisionDialog> createState()=>_VatOverlapDecisionDialogState();
}

class _VatOverlapDecisionDialogState extends State<_VatOverlapDecisionDialog> {
  final _reason=TextEditingController();
  final _evidence=TextEditingController();
  String _selected='needs_review';
  String? _error;
  @override
  void dispose(){
    _reason.dispose();_evidence.dispose();
    super.dispose();
  }
  void _confirm(){
    final reason=_reason.text.trim();
    final reference=_evidence.text.trim();
    if(reason.length<15 || (_selected=='separate_purchase'&&reference.length<5)){
      setState(()=>_error='Provide a reason of at least 15 characters'
        '${_selected=='separate_purchase'?' and a receipt/time reference':''}.');
      return;
    }
    Navigator.pop(context,VatOverlapDecision(
      _selected,reason,reference.isEmpty?null:reference));
  }
  @override
  Widget build(BuildContext context)=>AlertDialog(
    title:Text('Review rows ${widget.matchingRow} and ${widget.sourceRow}'),
    content:SizedBox(width:490,child:SingleChildScrollView(
      child:Column(mainAxisSize:MainAxisSize.min,
        crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Text('A matching date, merchant and amount does not prove '
            'the same purchase. Check the original receipts or fuel logs.'),
          const SizedBox(height:12),
          for(final pair in [
            (widget.matchingRow,widget.matching),
            (widget.sourceRow,widget.source),
          ])
            Padding(padding:const EdgeInsets.only(bottom:10),
              child:Text('Row ${pair.$1}: ${pair.$2['date']} · '
                '${pair.$2['vendor']} · ${pair.$2['currency']} '
                '${pair.$2['gross_amount']} (VAT ${pair.$2['vat_amount']})')),
          DropdownButtonFormField<String>(
            key:const ValueKey('vat_overlap_decision'),
            initialValue:_selected,isExpanded:true,
            decoration:const InputDecoration(labelText:'Decision'),
            items:const [
              DropdownMenuItem(value:'needs_review',
                child:Text('Not sure — keep pending')),
              DropdownMenuItem(value:'separate_purchase',
                child:Text('Two legitimate separate purchases')),
              DropdownMenuItem(value:'confirmed_duplicate',
                child:Text('Same transaction recorded twice')),
            ],
            onChanged:(v){if(v!=null)setState(()=>_selected=v);},
          ),
          const SizedBox(height:10),
          TextField(
            key:const ValueKey('vat_overlap_reason'),
            controller:_reason,maxLength:500,
            decoration:const InputDecoration(
              labelText:'Reason (minimum 15 characters)',
              hintText:'What evidence supports this decision?'),
          ),
          if(_selected=='separate_purchase')
            TextField(
              key:const ValueKey('vat_overlap_evidence'),
              controller:_evidence,maxLength:160,
              decoration:const InputDecoration(
                labelText:'Evidence reference (required)',
                hintText:'Receipt IDs or different purchase times'),
            ),
          if(_error!=null)
            Text(_error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
          const SizedBox(height:8),
          const Text('Saving this review creates an audit record only. '
            'It cannot bypass the financial import guard.'),
        ]),
    )),
    actions:[
      TextButton(onPressed:()=>Navigator.pop(context),
        child:const Text('Cancel')),
      FilledButton(
        key:const ValueKey('save_vat_overlap_decision'),
        onPressed:_confirm,
        child:const Text('Save review decision'),
      ),
    ],
  );
}
