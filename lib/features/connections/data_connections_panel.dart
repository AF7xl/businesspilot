import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/pilot_ui.dart';
import 'software_directory.dart';

typedef ConnectionStatusReader = Future<Map<String,dynamic>> Function();
typedef LoyverseAuthorizationStarter = Future<Map<String,dynamic>> Function();
typedef ExternalConnectionOpener = Future<bool> Function(Uri url);

/// A guided, customer-friendly entry point for data connections.
/// Other providers are intentionally not described as live integrations.
class DataConnectionsPanel extends StatefulWidget {
  const DataConnectionsPanel({
    super.key,
    required this.businessId,
    required this.onExpenseImport,
    required this.advancedTools,
    this.statusReader,
    this.startLoyverse,
    this.openExternal,
  });
  final String businessId;
  final VoidCallback onExpenseImport;
  final Widget advancedTools;
  final ConnectionStatusReader? statusReader;
  final LoyverseAuthorizationStarter? startLoyverse;
  final ExternalConnectionOpener? openExternal;

  @override
  State<DataConnectionsPanel> createState()=>_DataConnectionsPanelState();
}

class _DataConnectionsPanelState extends State<DataConnectionsPanel> {
  bool _loading=false, _connecting=false;
  String _status='unknown';
  String? _error, _message;
  DateTime? _lastSync;
  Uri? _pendingAuthorization;
  String _softwareType='not_sure';
  final _software=TextEditingController();

  @override
  void initState(){super.initState();_refresh();}
  @override
  void dispose(){_software.dispose();super.dispose();}
  @override
  void didUpdateWidget(covariant DataConnectionsPanel old) {
    super.didUpdateWidget(old);
    if(old.businessId!=widget.businessId) {
      _pendingAuthorization=null;_status='unknown';_refresh();
    }
  }

  Future<Map<String,dynamic>> _readStatus() async {
    final client=Supabase.instance.client;
    if(client.auth.currentSession==null) throw StateError('Sign in again.');
    final data=await client.rpc('get_loyverse_connection_status',
      params:{'p_business_id':widget.businessId});
    if(data is! Map) throw const FormatException('Unrecognized connection status');
    return Map<String,dynamic>.from(data);
  }

  Future<Map<String,dynamic>> _start() async {
    final client=Supabase.instance.client;
    final session=client.auth.currentSession;
    if(session==null) throw StateError('Sign in again.');
    final response=await client.functions.invoke('loyverse-start',
      headers:{'Authorization':'Bearer ${session.accessToken}'},
      body:{'business_id':widget.businessId});
    if(response.data is! Map) throw const FormatException('Connection service unavailable');
    final result=Map<String,dynamic>.from(response.data as Map);
    if(response.status!=200 || result['success']!=true) {
      throw StateError(result['message'] is String
        ?result['message']:'Loyverse connection is not available yet.');
    }
    return result;
  }

  Future<bool> _open(Uri uri) async =>
    launchUrl(uri,mode:LaunchMode.externalApplication);

  Future<void> _refresh() async {
    if(!mounted)return;
    setState((){
      _loading=true;_error=null;
    });
    try{
      final status=await (widget.statusReader??_readStatus)();
      const allowed={'not_connected','connected','pending','error','disconnected'};
      if(status['status'] is! String || !allowed.contains(status['status'])) {
        throw const FormatException('Unknown status');
      }
      if(!mounted)return;
      setState((){
        _status=status['status'] as String;
        _lastSync=status['last_synced_at'] is String
          ? DateTime.tryParse(status['last_synced_at'] as String)?.toLocal()
          : null;
        if(_status=='connected') _pendingAuthorization=null;
      });
    }catch(_){
      if(!mounted)return;
      setState((){
        _status='unknown';
        _error='We could not check the connection. Try Refresh.';
      });
    }finally{
      if(mounted)setState(()=>_loading=false);
    }
  }

  Future<void> _connect() async {
    if(_connecting||_loading||_status=='connected'||_status=='unknown')return;
    setState((){
      _connecting=true;_error=null;_message=null;_pendingAuthorization=null;
    });
    try{
      final raw=await (widget.startLoyverse??_start)();
      final link=raw['authorization_url'];
      final url=link is String ? Uri.tryParse(link) : null;
      if(raw['success']!=true ||
        url==null || url.scheme!='https' ||
        url.host!='api.loyverse.com' ||
        url.path!='/oauth/authorize' ||
        url.queryParameters['response_type']!='code' ||
        url.queryParameters['state']==null) {
        throw const FormatException('Unsafe or invalid authorization link.');
      }
      if(!mounted)return;
      _pendingAuthorization=url;
      final opened=await (widget.openExternal??_open)(url);
      if(!mounted)return;
      setState(()=>_message=opened
        ?'Approve access on the Loyverse page. Then come back and tap Refresh.'
        :'Your browser did not open. Tap Open Loyverse below.');
    }catch(e){
      if(!mounted)return;
      setState((){
        _error=e is StateError
          ?e.message
          :'Loyverse connection could not start. Try again or add a file.';
      });
    }finally{
      if(mounted)setState(()=>_connecting=false);
    }
  }

  String get _statusText => switch(_status) {
    'connected'=>'Connected',
    'pending'=>'Waiting for connection',
    'not_connected'=>'Not connected',
    'disconnected'=>'Disconnected',
    'error'=>'Needs attention',
    _=>'Status not available',
  };
  String get _syncText {
    final value=_lastSync;
    if(value==null)return 'Not synced yet';
    final date='${value.day.toString().padLeft(2,'0')}/'
      '${value.month.toString().padLeft(2,'0')}/${value.year}';
    return 'Last update: $date (your local time)';
  }

  Widget _loyverseCard() => PilotCard(child:Column(
    crossAxisAlignment:CrossAxisAlignment.start,children:[
      const PilotSectionTitle('Loyverse POS',
        subtitle:'Link your Loyverse account securely. No passwords are shared with BusinessPilot.',
        icon:Icons.point_of_sale_outlined),
      const SizedBox(height:14),
      Wrap(spacing:10,runSpacing:8,crossAxisAlignment:WrapCrossAlignment.center,children:[
        Chip(label:Text(_statusText)),
        if(_status=='connected') Text(_syncText,
          style:Theme.of(context).textTheme.bodySmall),
        TextButton.icon(
          onPressed:_loading||_connecting?null:_refresh,
          icon:const Icon(Icons.refresh_rounded,size:17),
          label:const Text('Refresh'),
        ),
      ]),
      if(_loading) const LinearProgressIndicator(minHeight:2),
      const SizedBox(height:14),
      if(_status=='connected')...[
        const PilotNotice('Your Loyverse account is linked. '
          'This does not mean every sale has been imported. '
          'Check the last update before relying on your reports.'),
      ]else if(_status=='unknown')...[
        const PilotNotice('We need to check the account before making changes. '
          'Tap Refresh.',isError:true),
      ]else if(_status=='error'||_status=='disconnected')...[
        const PilotNotice('Your previous connection needs help. '
          'Reconnecting safely is not available here yet.',isError:true),
      ]else...[
        FilledButton.icon(
          onPressed:_connecting||_loading?null:_connect,
          icon:_connecting
            ?const SizedBox(width:16,height:16,
              child:CircularProgressIndicator(strokeWidth:2,color:Colors.white))
            :const Icon(Icons.link_rounded,size:18),
          label:Text(_connecting?'Opening Loyverse…':'Connect Loyverse'),
        ),
        const SizedBox(height:8),
        Text('You will approve access in Loyverse. '
          'Come back here to check the connection.',
          style:Theme.of(context).textTheme.bodySmall),
      ],
      if(_error!=null)...[
        const SizedBox(height:12),
        PilotNotice(_error!,isError:true),
      ],
      if(_message!=null)...[
        const SizedBox(height:12),
        PilotNotice(_message!),
      ],
      if(_pendingAuthorization!=null&&_status!='connected')...[
        const SizedBox(height:8),
        TextButton.icon(
          onPressed:() async {
            final opened=await (widget.openExternal??_open)(_pendingAuthorization!);
            if(mounted&&!opened) {
              setState(()=>
                _error='The browser could not open. Please try again.');
            }
          },
          icon:const Icon(Icons.open_in_new,size:17),
          label:const Text('Open Loyverse'),
        ),
      ],
    ],
  ));

  Widget _unknownSoftware() => PilotCard(child:Column(
    crossAxisAlignment:CrossAxisAlignment.start,children:[
      const PilotSectionTitle('Using different software?',
        subtitle:'You do not need to know what a backend or API is.',
        icon:Icons.apps_outlined),
      const SizedBox(height:12),
      const Text('Where do you usually record sales or expenses?'),
      const SizedBox(height:8),
      Wrap(
        spacing:8,
        runSpacing:8,
        children:[
          for(final option in const [
            ('pos','A billing or POS app'),
            ('files','Excel or files'),
            ('not_sure','I am not sure'),
          ])
            ChoiceChip(
              label:Text(option.$2),
              selected:_softwareType==option.$1,
              onSelected:(selected) {
                if(selected) {
                  setState(()=>_softwareType=option.$1);
                }
              },
            ),
        ],
      ),
      if(_softwareType=='pos')...[
        const SizedBox(height:8),
        TextField(
          controller:_software,
          maxLength:100,
          decoration:const InputDecoration(
            labelText:'App name (if you know it)',
            hintText:'For example, the name on your billing screen',
          ),
        ),
        Text('We support a direct Loyverse connection today '
          'only when the connection service is configured. '
          'Other apps may need a CSV export.',
          style:Theme.of(context).textTheme.bodySmall),
      ]else if(_softwareType=='not_sure')...[
        const PilotNotice('Look at the name or logo on your billing screen, '
          'check the top of a receipt, or ask the person who set up your billing. '
          'You can still start with a file.',icon:Icons.help_outline),
      ]else...[
        const PilotNotice('Great. Export your expense list as a CSV file '
          'and add it to BusinessPilot. You do not need to connect an account.'),
      ],
      const SizedBox(height:14),
      OutlinedButton.icon(
        onPressed:widget.onExpenseImport,
        icon:const Icon(Icons.upload_file_outlined,size:18),
        label:const Text('Upload expense file'),
      ),
    ],
  ));

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('Data Connections',
        style:Theme.of(context).textTheme.headlineMedium),
      const SizedBox(height:6),
      Text('Connect your software or add a file. '
        'Choose the option that is easiest for you.',
        style:Theme.of(context).textTheme.bodyMedium),
      const SizedBox(height:18),
      _loyverseCard(),
      const SizedBox(height:14),
      SoftwareDirectory(
        businessId:widget.businessId,
        onExpenseImport:widget.onExpenseImport,
      ),
      const SizedBox(height:14),
      _unknownSoftware(),
      const SizedBox(height:14),
      PilotCard(child:ExpansionTile(
        initiallyExpanded:false,
        tilePadding:EdgeInsets.zero,
        childrenPadding:EdgeInsets.zero,
        title:const Text('Advanced tools'),
        subtitle:const Text('Extra connection and testing options for technical support.'),
        children:[widget.advancedTools],
      )),
    ],
  );
}
