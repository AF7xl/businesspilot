import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/pilot_ui.dart';
import 'software_catalog.dart';

typedef RequestSoftwareConnection = Future<Map<String,dynamic>> Function(
  String providerCode,String? softwareName);

/// Provider discovery does not claim an API is operational merely because a
/// provider appears in the catalog. New integration requests have no tokens.
class SoftwareDirectory extends StatefulWidget {
  const SoftwareDirectory({
    super.key,required this.businessId,required this.onExpenseImport,
    this.requestConnection,
  });
  final String businessId;
  final VoidCallback onExpenseImport;
  final RequestSoftwareConnection? requestConnection;

  @override
  State<SoftwareDirectory> createState()=>_SoftwareDirectoryState();
}

class _SoftwareDirectoryState extends State<SoftwareDirectory> {
  final _search=TextEditingController();
  final _otherName=TextEditingController();
  bool _showAll=false, _submitting=false;
  String? _notice, _error;
  final Set<String> _requested={};

  @override
  void dispose(){
    _search.dispose();
    _otherName.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant SoftwareDirectory old) {
    super.didUpdateWidget(old);
    if(old.businessId!=widget.businessId) {
      _requested.clear();
      _notice=null;
      _error=null;
    }
  }

  Future<Map<String,dynamic>> _request(String code,String? name) async {
    final client=Supabase.instance.client;
    if(client.auth.currentSession==null) {
      throw StateError('Please sign in again.');
    }
    final result=await client.rpc('request_business_integration',params:{
      'p_business_id':widget.businessId,
      'p_provider_code':code,
      'p_software_name':name,
    });
    if(result is! Map) throw const FormatException('Request unavailable');
    return Map<String,dynamic>.from(result);
  }

  Future<void> _submit(String code,[String? name]) async {
    if(_submitting)return;
    final custom=name?.trim();
    if(code=='other' && (custom==null||custom.isEmpty)){
      setState(()=>_error='Enter the app name if you know it.');
      return;
    }
    if(custom!=null && custom.length>100){
      setState(()=>_error='The app name is too long.');
      return;
    }
    setState((){_submitting=true;_error=null;_notice=null;});
    try {
      final result=await (widget.requestConnection??_request)(
        code,code=='other'?custom:null);
      if(result['success']!=true ||
        result['request_id'] is! String ||
        result['already_requested'] is! bool) {
        throw const FormatException('Invalid response');
      }
      if(!mounted)return;
      setState((){
        _requested.add(code);
        _notice=result['already_requested']==true
          ?'You have already requested this connection.'
          :'Request saved. We will use customer requests to decide what to support next. '
            'This does not connect your account yet.';
      });
    }catch(_){
      if(!mounted)return;
      setState(()=>_error='We could not save your request. Please try again later.');
    }finally {
      if(mounted)setState(()=>_submitting=false);
    }
  }

  String _status(SoftwareConnector item)=>switch(item.availability){
    ConnectorAvailability.pilot=>'Staging pilot',
    ConnectorAvailability.planned=>'Not available yet',
    ConnectorAvailability.fileExport=>'File option',
  };

  Widget _item(SoftwareConnector item) {
    final isPilot=item.availability==ConnectorAvailability.pilot;
    final export=item.availability==ConnectorAvailability.fileExport;
    return Padding(
      padding:const EdgeInsets.symmetric(vertical:7),
      child:Column(
        crossAxisAlignment:CrossAxisAlignment.start,
        children:[
          Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Expanded(child:Column(
              crossAxisAlignment:CrossAxisAlignment.start,children:[
                Text(item.name,style:Theme.of(context).textTheme.titleMedium),
                const SizedBox(height:3),
                Text(item.category,style:Theme.of(context).textTheme.bodySmall),
              ],
            )),
            const SizedBox(width:8),
            Chip(label:Text(_status(item))),
          ]),
          const SizedBox(height:6),
          Text(item.guidance,style:Theme.of(context).textTheme.bodySmall),
          const SizedBox(height:6),
          if(export)
            TextButton.icon(
              onPressed:widget.onExpenseImport,
              icon:const Icon(Icons.upload_file_outlined,size:17),
              label:const Text('Upload expense CSV'),
            )
          else if(isPilot)
            Text('Use Connect Loyverse above.',
              style:Theme.of(context).textTheme.bodySmall)
          else
            TextButton.icon(
              onPressed:_submitting||_requested.contains(item.code)
                ?null:()=>_submit(item.code),
              icon:const Icon(Icons.add_circle_outline,size:17),
              label:Text(_requested.contains(item.code)
                ?'Requested':'Request this connection'),
            ),
          const Divider(color:AppColors.border),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context){
    final matches=searchSoftwareCatalog(_search.text);
    final visible=_showAll||_search.text.trim().isNotEmpty
      ?matches:matches.take(5).toList();
    return PilotCard(child:Column(
      crossAxisAlignment:CrossAxisAlignment.start,
      children:[
        const PilotSectionTitle('Find your software',
          subtitle:'See supported options. If your software is missing, '
            'tell us its name. We never ask for passwords or API keys.',
          icon:Icons.search_rounded),
        const SizedBox(height:12),
        TextField(
          controller:_search,
          onChanged:(_)=>setState((){}),
          decoration:const InputDecoration(
            hintText:'Search by app name, e.g. Zoho or Shopify',
            prefixIcon:Icon(Icons.search_rounded),
          ),
        ),
        const SizedBox(height:12),
        if(matches.isEmpty)...[
          const Text('We do not have this software in our list yet.'),
        ]else...[
          for(final item in visible)_item(item),
          if(matches.length>5&&_search.text.trim().isEmpty)
            TextButton(
              onPressed:()=>setState(()=>_showAll=!_showAll),
              child:Text(_showAll?'Show fewer':'Show all software'),
            ),
        ],
        const SizedBox(height:8),
        Text('Do not see your software?',
          style:Theme.of(context).textTheme.titleMedium),
        const SizedBox(height:7),
        TextField(
          controller:_otherName,
          maxLength:100,
          decoration:const InputDecoration(
            labelText:'Name shown in your app or on receipts',
            hintText:'For example, My Billing System',
          ),
        ),
        OutlinedButton.icon(
          onPressed:_submitting?null:()=>_submit('other',_otherName.text),
          icon:const Icon(Icons.send_outlined,size:17),
          label:const Text('Request my software'),
        ),
        if(_submitting)...[
          const SizedBox(height:10),
          const LinearProgressIndicator(minHeight:2),
        ],
        if(_notice!=null)...[
          const SizedBox(height:10),
          PilotNotice(_notice!),
        ],
        if(_error!=null)...[
          const SizedBox(height:10),
          PilotNotice(_error!,isError:true),
        ],
      ],
    ));
  }
}
