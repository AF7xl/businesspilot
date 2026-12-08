import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/pilot_ui.dart';
import '../uploads/data_upload_center.dart';
import 'platform_blueprint_page.dart';

enum WorkspacePage { overview, data, blueprint, settings }

typedef OverviewReader = Future<Map<String,dynamic>> Function();

/// Customer workspace. Legacy POS and testing controls are intentionally not
/// reachable from this shell. The old workflow is preserved in LegacyHomePage
/// for investigation and future development only.
class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.business,
    this.overviewReader,
    this.onSignOut,
  });

  final Map<String,dynamic> business;
  final OverviewReader? overviewReader;
  final Future<void> Function()? onSignOut;

  @override
  State<HomePage> createState()=>_HomePageState();
}

class _HomePageState extends State<HomePage> {
  final GlobalKey<ScaffoldState> _scaffoldKey=GlobalKey<ScaffoldState>();
  WorkspacePage _page=WorkspacePage.overview;
  bool _loading=false;
  bool _signingOut=false;
  String? _overviewError;
  Map<String,dynamic>? _summary;
  int _requestNumber=0;

  String get _name {
    final name=widget.business['name'];
    return name is String && name.trim().isNotEmpty?name.trim():'My business';
  }

  String get _currency {
    final value=widget.business['currency'];
    return value is String&&value.isNotEmpty?value:'—';
  }

  String get _businessId => widget.business['id'] as String;

  @override
  void initState(){
    super.initState();
    _refreshOverview();
  }

  @override
  void didUpdateWidget(covariant HomePage oldWidget){
    super.didUpdateWidget(oldWidget);
    if(oldWidget.business['id']!=widget.business['id']){
      _page=WorkspacePage.overview;
      _summary=null;
      _refreshOverview();
    }
  }

  Future<Map<String,dynamic>> _readOverview()async{
    final client=Supabase.instance.client;
    if(client.auth.currentSession==null)throw StateError('Please sign in again');
    final dynamic raw=await client.rpc('get_business_expense_insights',
      params:{'p_business_id':_businessId});
    if(raw is! Map)throw const FormatException('Invalid report');
    return Map<String,dynamic>.from(raw);
  }

  Future<void> _refreshOverview()async{
    final request=++_requestNumber;
    if(!mounted)return;
    setState((){
      _loading=true;
      _overviewError=null;
    });
    try{
      final data=await (widget.overviewReader??_readOverview)();
      if(data['success']!=true || data['read_only']!=true ||
        data['database_writes']!=0 ||
        data['expense_count'] is! num ||
        data['currency_totals'] is! List ||
        data['recent_imports'] is! List){
        throw const FormatException('Invalid read-only data');
      }
      if(!mounted||request!=_requestNumber)return;
      setState(()=>_summary=data);
    }catch(_){
      if(!mounted||request!=_requestNumber)return;
      setState((){
        _summary=null;
        _overviewError='Your latest summary could not be loaded. Try again.';
      });
    }finally{
      if(mounted && request==_requestNumber){
        setState(()=>_loading=false);
      }
    }
  }

  void _open(WorkspacePage page){
    if(_page==page)return;
    setState(()=>_page=page);
    if(page==WorkspacePage.overview)_refreshOverview();
    if(_scaffoldKey.currentState?.isDrawerOpen==true){
      _scaffoldKey.currentState?.closeDrawer();
    }
  }

  Future<void> _signOut()async{
    if(_signingOut)return;
    setState(()=>_signingOut=true);
    try{
      if(widget.onSignOut!=null){
        await widget.onSignOut!();
      }else{
        await Supabase.instance.client.auth.signOut();
      }
    }catch(_){
      if(mounted){
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content:Text('Sign out failed. Please try again.')));
      }
    }finally{
      if(mounted)setState(()=>_signingOut=false);
    }
  }

  @override
  Widget build(BuildContext context){
    return LayoutBuilder(builder:(context,constraints){
      final desktop=constraints.maxWidth>=910;
      return Scaffold(
        key:_scaffoldKey,
        drawer:desktop?null:Drawer(
          width:280,
          child:SafeArea(child:_sidebar(drawer:true)),
        ),
        appBar:desktop?null:AppBar(
          backgroundColor:AppColors.canvas,
          toolbarHeight:65,
          title:const Text('BusinessPilot',
            style:TextStyle(fontWeight:FontWeight.w800,letterSpacing:-0.6)),
          actions:[
            IconButton(
              key:const ValueKey('mobile_account'),
              tooltip:'Business settings',
              onPressed:()=>_open(WorkspacePage.settings),
              icon:const Icon(Icons.account_circle_outlined),
            ),
            const SizedBox(width:10),
          ],
        ),
        body:Row(children:[
          if(desktop)
            SizedBox(width:262,child:_sidebar(drawer:false)),
          Expanded(child:Column(children:[
            if(desktop)_topbar(),
            Expanded(child:SingleChildScrollView(
              key:ValueKey('workspace_scroll_${_page.name}'),
              padding:EdgeInsets.fromLTRB(
                desktop?32:17,desktop?25:17,desktop?32:17,40),
              child:Center(child:ConstrainedBox(
                constraints:const BoxConstraints(maxWidth:1060),
                child:AnimatedSwitcher(
                  duration:const Duration(milliseconds:240),
                  switchInCurve:Curves.easeOutCubic,
                  switchOutCurve:Curves.easeInCubic,
                  child:KeyedSubtree(
                    key:ValueKey('workspace_${_page.name}'),
                    child:switch(_page){
                      WorkspacePage.overview=>_overview(),
                      WorkspacePage.data=>DataUploadCenter(
                        key:ValueKey('upload_$_businessId'),
                        businessId:_businessId,
                      ),
                      WorkspacePage.blueprint=>const PlatformBlueprintPage(),
                      WorkspacePage.settings=>_settings(),
                    },
                  ),
                ),
              )),
            )),
          ])),
        ]),
      );
    });
  }

  Widget _sidebar({required bool drawer}){
    return Container(
      decoration:const BoxDecoration(
        color:Colors.white,
        border:Border(right:BorderSide(color:AppColors.border)),
      ),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Padding(
          padding:const EdgeInsets.fromLTRB(21,25,16,24),
          child:Row(children:[
            Container(
              width:43,height:43,
              decoration:BoxDecoration(
                gradient:const LinearGradient(colors:[
                  AppColors.blue,AppColors.deep]),
                borderRadius:BorderRadius.circular(15),
              ),
              child:const Icon(Icons.auto_graph_rounded,color:Colors.white,size:24),
            ),
            const SizedBox(width:11),
            const Expanded(child:Column(
              crossAxisAlignment:CrossAxisAlignment.start,
              children:[
                Text('BusinessPilot',style:TextStyle(
                  fontSize:18,fontWeight:FontWeight.w800,
                  letterSpacing:-0.5,color:AppColors.navy)),
                Text('INTELLIGENT WORKSPACE',style:TextStyle(
                  fontSize:8.5,color:AppColors.gold,
                  letterSpacing:1.25,fontWeight:FontWeight.w800)),
              ],
            )),
          ]),
        ),
        Padding(
          padding:const EdgeInsets.symmetric(horizontal:13),
          child:Container(
            padding:const EdgeInsets.all(13),
            decoration:BoxDecoration(
              color:AppColors.canvas,
              borderRadius:BorderRadius.circular(15),
              border:Border.all(color:AppColors.border),
            ),
            child:Row(children:[
              const Icon(Icons.storefront_rounded,
                size:20,color:AppColors.blue),
              const SizedBox(width:11),
              Expanded(child:Column(
                crossAxisAlignment:CrossAxisAlignment.start,children:[
                  Text(_name,maxLines:1,overflow:TextOverflow.ellipsis,
                    style:const TextStyle(fontWeight:FontWeight.w700,
                      color:AppColors.navy,fontSize:13.5)),
                  Text('Business workspace · $_currency',
                    style:const TextStyle(color:AppColors.muted,fontSize:11)),
                ],
              )),
            ]),
          ),
        ),
        const SizedBox(height:26),
        const Padding(
          padding:EdgeInsets.symmetric(horizontal:26),
          child:Text('WORKSPACE',style:TextStyle(
            color:AppColors.muted,letterSpacing:1.2,
            fontSize:10,fontWeight:FontWeight.w800)),
        ),
        const SizedBox(height:10),
        _nav(WorkspacePage.overview,Icons.space_dashboard_outlined,
          'Business Overview'),
        _nav(WorkspacePage.data,Icons.cloud_upload_outlined,'Data Workspace'),
        _nav(WorkspacePage.blueprint,Icons.architecture_outlined,
          'Platform Blueprint'),
        const Spacer(),
        const Padding(
          padding:EdgeInsets.symmetric(horizontal:24),
          child:Divider(color:AppColors.border),
        ),
        _nav(WorkspacePage.settings,Icons.tune_rounded,'Settings'),
        Padding(
          padding:const EdgeInsets.fromLTRB(14,6,14,20),
          child:TextButton.icon(
            onPressed:_signingOut?null:_signOut,
            icon:const Icon(Icons.logout_rounded,size:19),
            label:Text(_signingOut?'Signing out…':'Sign out'),
          ),
        ),
      ]),
    );
  }

  Widget _nav(WorkspacePage page,IconData icon,String text){
    final selected=_page==page;
    return Padding(
      padding:const EdgeInsets.symmetric(horizontal:12,vertical:3),
      child:Material(
        color:selected?AppColors.softBlue:Colors.transparent,
        borderRadius:BorderRadius.circular(13),
        child:InkWell(
          key:ValueKey('nav_${page.name}'),
          borderRadius:BorderRadius.circular(13),
          onTap:()=>_open(page),
          child:Padding(
            padding:const EdgeInsets.symmetric(horizontal:15,vertical:14),
            child:Row(children:[
              Icon(icon,size:21,
                color:selected?AppColors.blue:AppColors.muted),
              const SizedBox(width:12),
              Expanded(child:Text(text,style:TextStyle(
                fontSize:13.5,
                fontWeight:selected?FontWeight.w800:FontWeight.w600,
                color:selected?AppColors.blue:AppColors.navy))),
              if(selected)Container(
                width:5,height:18,
                decoration:BoxDecoration(color:AppColors.gold,
                  borderRadius:BorderRadius.circular(5)),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _topbar(){
    return Container(
      padding:const EdgeInsets.symmetric(horizontal:32,vertical:16),
      decoration:const BoxDecoration(
        color:Colors.white,
        border:Border(bottom:BorderSide(color:AppColors.border)),
      ),
      child:Row(children:[
        Text(switch(_page){
          WorkspacePage.overview=>'Business Overview',
          WorkspacePage.data=>'Data Workspace',
          WorkspacePage.blueprint=>'Platform Blueprint',
          WorkspacePage.settings=>'Settings',
        },style:Theme.of(context).textTheme.titleMedium),
        const Spacer(),
        const Icon(Icons.lock_outline,size:15,color:AppColors.blue),
        const SizedBox(width:7),
        Text('Private workspace',
          style:Theme.of(context).textTheme.bodySmall),
        const SizedBox(width:17),
        const CircleAvatar(
          radius:17,backgroundColor:AppColors.softBlue,
          child:Icon(Icons.person_outline,size:19,color:AppColors.blue)),
      ]),
    );
  }

  Widget _overview(){
    final data=_summary;
    final expenseCount=data?['expense_count'] as num?;
    final currencies=(data?['currency_totals'] as List?)??[];
    final imports=(data?['recent_imports'] as List?)??[];
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      _hero(),
      const SizedBox(height:24),
      Row(children:[
        const Expanded(child:PilotSectionTitle('Business Overview',
          subtitle:'A clear starting point for understanding your data.')),
        IconButton(
          key:const ValueKey('refresh_overview'),
          tooltip:'Refresh overview',
          onPressed:_loading?null:_refreshOverview,
          icon:const Icon(Icons.refresh_rounded),
        ),
      ]),
      if(_loading)...[
        const SizedBox(height:14),
        const LinearProgressIndicator(minHeight:2),
      ],
      if(_overviewError!=null)...[
        const SizedBox(height:14),
        PilotNotice(_overviewError!,isError:true),
      ],
      const SizedBox(height:16),
      LayoutBuilder(builder:(context,layout){
        final small=layout.maxWidth<640;
        final cardWidth=small?layout.maxWidth:(layout.maxWidth-16)/2;
        return Wrap(spacing:16,runSpacing:16,children:[
          SizedBox(width:cardWidth,child:PilotMetric(
            label:'Imported expense records',
            value:expenseCount==null?'—':expenseCount.toInt().toString(),
            note:'Records from your validated expense uploads',
            icon:Icons.receipt_long_outlined)),
          SizedBox(width:cardWidth,child:PilotMetric(
            label:'Currency groups',
            value:data==null?'—':'${currencies.length}',
            note:'We never combine different currencies',
            icon:Icons.account_balance_wallet_outlined)),
        ]);
      }),
      if(data?['date_quality'] is Map &&
          (data!['date_quality'] as Map)['suspected_day_month_inversion']==true)...[
        const SizedBox(height:12),
        const PilotNotice('Date-quality warning: some recorded expense '
          'dates may be wrong. These totals are posted values, not '
          'independently verified monthly business performance.',
          isError:true),
      ],
      const SizedBox(height:18),
      if(data==null && !_loading)
        _gentleState('Your overview is ready for business data',
          'Open Data Workspace to upload your first Excel or CSV report. '
          'BusinessPilot will show only figures supported by your records.',
          Icons.table_chart_outlined)
      else if(data!=null && currencies.isEmpty)
        _gentleState('Start with your first expense file',
          'No validated expense totals are available yet. '
          'Upload a file to see spending insights.',
          Icons.folder_open_outlined)
      else if(currencies.isNotEmpty)...[
        PilotCard(child:Column(
          crossAxisAlignment:CrossAxisAlignment.start,children:[
            const PilotSectionTitle('Recorded spending',
              subtitle:'Posted expense amounts by currency. Reporting dates and coverage may need review.',
              icon:Icons.insights_outlined),
            const SizedBox(height:14),
            for(final raw in currencies)
              if(raw is Map)...[
                Padding(
                  padding:const EdgeInsets.symmetric(vertical:9),
                  child:Row(children:[
                    Expanded(child:Text('${raw['currency']??'—'}',
                      style:Theme.of(context).textTheme.titleMedium)),
                    Text(_money(raw['total']),
                      style:Theme.of(context).textTheme.titleLarge),
                  ]),
                ),
                const Divider(color:AppColors.border),
              ],
          ],
        )),
      ],
      const SizedBox(height:18),
      PilotCard(child:Row(children:[
        Container(
          width:46,height:46,
          decoration:BoxDecoration(
            color:AppColors.paleGold,
            borderRadius:BorderRadius.circular(14)),
          child:const Icon(Icons.folder_copy_outlined,
            color:AppColors.gold,size:22),
        ),
        const SizedBox(width:13),
        Expanded(child:Column(
          crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('Recent upload activity',
              style:Theme.of(context).textTheme.titleMedium),
            const SizedBox(height:5),
            Text(data==null?'Activity is currently unavailable':
              imports.isEmpty?'No expense uploads recorded yet':
              '${imports.length} recent import record(s)',
              style:Theme.of(context).textTheme.bodySmall),
          ],
        )),
        IconButton(
          key:const ValueKey('open_data_from_overview'),
          tooltip:'Open Data Workspace',
          onPressed:()=>_open(WorkspacePage.data),
          icon:const Icon(Icons.arrow_forward_rounded),
        ),
      ])),
      const SizedBox(height:19),
      Text('More analysis will appear as verified business-data types become available.',
        style:Theme.of(context).textTheme.bodySmall),
    ]);
  }

  String _money(Object? value){
    final parsed=value is num?value:num.tryParse('$value');
    return parsed==null?'—':parsed.toStringAsFixed(2);
  }

  Widget _hero(){
    return Container(
      width:double.infinity,
      padding:const EdgeInsets.symmetric(horizontal:26,vertical:28),
      decoration:BoxDecoration(
        gradient:const LinearGradient(
          begin:Alignment.topLeft,end:Alignment.bottomRight,
          colors:[AppColors.deep,AppColors.blue],
        ),
        borderRadius:BorderRadius.circular(26),
      ),
      child:LayoutBuilder(builder:(context,layout){
        final compact=layout.maxWidth<570;
        final heading=Column(
          crossAxisAlignment:CrossAxisAlignment.start,children:[
            const Text('WELCOME TO YOUR WORKSPACE',
              style:TextStyle(color:Color(0xFFD2B88B),
                letterSpacing:1.7,fontSize:10,
                fontWeight:FontWeight.w800)),
            const SizedBox(height:13),
            Text(_name,maxLines:2,overflow:TextOverflow.ellipsis,
              style:TextStyle(fontSize:compact?26:34,
                fontWeight:FontWeight.w800,
                color:Colors.white,letterSpacing:-0.7)),
            const SizedBox(height:9),
            const Text('Your business data, explained clearly.',
              style:TextStyle(color:Color(0xFFD8E7E1),
                fontSize:14,height:1.5)),
            const SizedBox(height:22),
            FilledButton.icon(
              key:const ValueKey('hero_upload'),
              onPressed:()=>_open(WorkspacePage.data),
              style:FilledButton.styleFrom(
                backgroundColor:Colors.white,
                foregroundColor:AppColors.deep),
              icon:const Icon(Icons.upload_file_outlined,size:19),
              label:const Text('Open Data Workspace'),
            ),
          ],
        );
        if(compact)return heading;
        return Row(children:[
          Expanded(child:heading),
          const SizedBox(width:18),
          Container(
            width:142,height:142,
            decoration:BoxDecoration(
              shape:BoxShape.circle,
              border:Border.all(color:const Color(0x4482B7A7),width:1),
            ),
            child:Center(child:Container(
              width:100,height:100,
              decoration:BoxDecoration(
                shape:BoxShape.circle,
                color:const Color(0x1855A38D),
                border:Border.all(color:const Color(0x557BB5A5)),
              ),
              child:const Icon(Icons.auto_graph_rounded,
                size:53,color:Color(0xFFD8C6A4)),
            )),
          ),
        ]);
      }),
    );
  }

  Widget _gentleState(String heading,String description,IconData icon){
    return PilotCard(
      child:Padding(
        padding:const EdgeInsets.symmetric(vertical:18),
        child:Column(children:[
          Container(
            padding:const EdgeInsets.all(16),
            decoration:const BoxDecoration(
              color:AppColors.softBlue,shape:BoxShape.circle),
            child:Icon(icon,size:27,color:AppColors.blue)),
          const SizedBox(height:15),
          Text(heading,textAlign:TextAlign.center,
            style:Theme.of(context).textTheme.titleLarge),
          const SizedBox(height:7),
          Text(description,textAlign:TextAlign.center,
            style:Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height:17),
          OutlinedButton.icon(
            onPressed:()=>_open(WorkspacePage.data),
            icon:const Icon(Icons.arrow_forward_rounded,size:17),
            label:const Text('Go to Data Workspace')),
        ]),
      ),
    );
  }

  Widget _settings(){
    final account=widget.onSignOut!=null
      ?'Signed-in account'
      :(Supabase.instance.client.auth.currentUser?.email??'—');
    final details=<String,String>{
      'Business name':_name,
      'Industry':'${widget.business['industry']??'—'}',
      'Currency':_currency,
      'Country':'${widget.business['country_code']??'—'}',
      'Time zone':'${widget.business['timezone']??'—'}',
      'Account':account,
    };
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      const PilotSectionTitle('Business Settings',
        subtitle:'Your business information and account.',
        icon:Icons.tune_rounded),
      const SizedBox(height:22),
      PilotCard(child:Column(
        crossAxisAlignment:CrossAxisAlignment.start,children:[
          const PilotSectionTitle('Business Profile',
            subtitle:'These details help us show the right currency and dates.'),
          const SizedBox(height:16),
          for(final item in details.entries)...[
            Padding(padding:const EdgeInsets.symmetric(vertical:10),
              child:LayoutBuilder(builder:(context,layout){
                final narrow=layout.maxWidth<340;
                if(narrow) {
                  return Column(
                    crossAxisAlignment:CrossAxisAlignment.start,children:[
                      Text(item.key,style:Theme.of(context).textTheme.bodySmall),
                      const SizedBox(height:4),
                      SelectableText(item.value,
                        style:Theme.of(context).textTheme.titleMedium),
                    ]);
                }
                return Row(children:[
                  SizedBox(width:130,child:Text(item.key,
                    style:Theme.of(context).textTheme.bodySmall)),
                  Expanded(child:SelectableText(item.value,
                    style:Theme.of(context).textTheme.titleMedium)),
                ]);
              })),
            const Divider(color:AppColors.border),
          ],
        ],
      )),
      const SizedBox(height:16),
      PilotCard(child:Column(
        crossAxisAlignment:CrossAxisAlignment.start,children:[
          const PilotSectionTitle('Account',
            subtitle:'Manage your current session securely.'),
          const SizedBox(height:15),
          OutlinedButton.icon(
            onPressed:_signingOut?null:_signOut,
            icon:const Icon(Icons.logout_rounded,size:18),
            label:Text(_signingOut?'Signing out…':'Sign out'),
          ),
        ],
      )),
    ]);
  }
}
