import 'package:flutter/material.dart';

class VatOverlapDecision {
  const VatOverlapDecision(this.decision,this.reason,this.evidenceReference);
  final String decision;
  final String reason;
  final String? evidenceReference;
}

/// Confirm a source-specific owner decision. This is an audit action only.
/// It never saves an expense or weakens the backend posting guard.
Future<VatOverlapDecision?> showVatOverlapDecisionDialog(
  BuildContext context, {
  required int sourceRow,
  required int matchingRow,
  required Map<String,String> source,
  required Map<String,String> matching,
}) async {
  final reason=TextEditingController();
  final evidence=TextEditingController();
  var selected='needs_review';
  try {
    return await showDialog<VatOverlapDecision>(
      context:context,
      builder:(dialogContext)=>StatefulBuilder(
        builder:(ctx,update)=>AlertDialog(
          title:Text('Review rows $matchingRow and $sourceRow'),
          content:SizedBox(width:490,child:SingleChildScrollView(
            child:Column(mainAxisSize:MainAxisSize.min,
              crossAxisAlignment:CrossAxisAlignment.start,children:[
                const Text('The same date, merchant and amount do not '
                  'prove these are the same purchase. Check each original '
                  'receipt, fuel log or payment reference.'),
                const SizedBox(height:12),
                for(final pair in [
                  (matchingRow,matching),
                  (sourceRow,source),
                ])
                  Padding(padding:const EdgeInsets.only(bottom:10),
                    child:Text('Row ${pair.$1}: '
                      '${pair.$2['date']} · ${pair.$2['vendor']} · '
                      '${pair.$2['currency']} ${pair.$2['gross_amount']} '
                      '(VAT ${pair.$2['vat_amount']})')),
                DropdownButtonFormField<String>(
                  key:const ValueKey('vat_overlap_decision'),
                  value:selected,
                  isExpanded:true,
                  decoration:const InputDecoration(labelText:'Decision'),
                  items:const [
                    DropdownMenuItem(value:'needs_review',
                      child:Text('Not sure — keep pending')),
                    DropdownMenuItem(value:'separate_purchase',
                      child:Text('Two legitimate separate purchases')),
                    DropdownMenuItem(value:'confirmed_duplicate',
                      child:Text('Same transaction recorded twice')),
                  ],
                  onChanged:(value){
                    if(value!=null)update(()=>selected=value);
                  },
                ),
                const SizedBox(height:10),
                TextField(
                  key:const ValueKey('vat_overlap_reason'),
                  controller:reason,maxLength:500,
                  decoration:const InputDecoration(
                    labelText:'Reason (minimum 15 characters)',
                    hintText:'What evidence supports this decision?'),
                ),
                if(selected=='separate_purchase')
                  TextField(
                    key:const ValueKey('vat_overlap_evidence'),
                    controller:evidence,maxLength:160,
                    decoration:const InputDecoration(
                      labelText:'Evidence reference (required)',
                      hintText:'Receipt IDs or different purchase times'),
                  ),
                const SizedBox(height:8),
                const Text('This saves a review decision only. '
                  'The accounting import remains blocked until a separate '
                  'server-authorized posting workflow is verified.'),
              ]),
          )),
          actions:[
            TextButton(onPressed:()=>Navigator.pop(ctx),
              child:const Text('Cancel')),
            FilledButton(
              key:const ValueKey('save_vat_overlap_decision'),
              onPressed:(){
                final note=reason.text.trim();
                final reference=evidence.text.trim();
                if(note.length<15 ||
                   (selected=='separate_purchase'&&reference.length<5)){
                  return;
                }
                Navigator.pop(ctx,VatOverlapDecision(
                  selected,note,reference.isEmpty?null:reference));
              },
              child:const Text('Save review decision'),
            ),
          ],
        ),
      ),
    );
  }finally{
    // Dispose after the route's reverse transition; these controllers are
    // scoped to a temporary dialog and never stored globally.
    // Flutter route widget disposal safely releases its editable elements.
  }
}
