
const SUPABASE_URL="https://aibybjmsrfxkuncrappo.supabase.co";
const SUPABASE_ANON_KEY="sb_publishable_t-CRsg0cSlNh_C88a6ZndQ_C1zCg8Ft";
const db=window.supabase.createClient(SUPABASE_URL,SUPABASE_ANON_KEY,{auth:{autoRefreshToken:true,persistSession:true,detectSessionInUrl:true}});
const $=id=>document.getElementById(id);
function filterCashSelect(selectId,rows,branchId,placeholder="اختر الصندوق أو البنك"){const el=$(selectId);if(!el)return;const previous=el.value;const available=(rows||[]).filter(x=>x.branch_id===branchId);el.innerHTML='<option value="">'+esc(placeholder)+'</option>'+available.map(x=>'<option value="'+x.id+'">'+esc(x.name)+(x.account_kind?' ('+esc(x.account_kind)+')':'')+'</option>').join("");if(available.some(x=>x.id===previous))el.value=previous;else if(available.length)el.value=available[0].id;}
let sessionUser=null,currentOrg=null,currentRole=null,currentActivity=null,selectedActivityId=null,organizationActivities=[],branches=[],validOrganizations=[],modules=[],activeModule="dashboard",tableRows=[];
const labels={name:"الاسم",full_name:"اسم الموظف",party_type:"نوع الطرف",phone:"الهاتف",email:"البريد الإلكتروني",address:"العنوان",tax_number:"الرقم الضريبي",sku:"رمز الصنف",barcode:"الباركود",unit_name:"الوحدة",product_type:"نوع الصنف",cost_price:"تكلفة الوحدة",sale_price:"سعر البيع",minimum_quantity:"حد التنبيه",is_visible_in_pos:"ظاهر في نقطة البيع",is_active:"نشط",created_at:"تاريخ الإنشاء",status:"الحالة",invoice_number:"رقم الفاتورة",bill_number:"رقم الفاتورة",invoice_date:"تاريخ الفاتورة",bill_date:"تاريخ الفاتورة",grand_total:"الإجمالي",currency_code:"العملة",expense_number:"رقم المصروف",expense_date:"تاريخ المصروف",amount:"المبلغ",tax_amount:"الضريبة",account_code:"رمز الحساب",name_ar:"اسم الحساب",account_type:"نوع الحساب",normal_balance:"طبيعة الحساب",entry_number:"رقم القيد",entry_date:"تاريخ القيد",description:"البيان",debit:"مدين",credit:"دائن",quantity_on_hand:"الكمية المتاحة",weighted_average_cost:"متوسط التكلفة",inventory_value:"قيمة المخزون",below_minimum:"أقل من الحد",balance:"الرصيد",account_kind:"نوع الحساب النقدي",receivable_balance:"رصيد العملاء",payable_balance:"رصيد الموردين",period_start:"بداية الفترة",period_end:"نهاية الفترة",total_gross:"إجمالي الرواتب",total_deductions:"الاستقطاعات",total_net:"صافي الرواتب",paid_amount:"المدفوع",outstanding_amount:"المتبقي",payment_status:"حالة الدفع",order_number:"رقم أمر الإنتاج",order_date:"تاريخ الإنتاج",transfer_number:"رقم التحويل",transfer_date:"تاريخ التحويل",adjustment_number:"رقم التسوية",adjustment_date:"تاريخ التسوية",module_code:"القسم"};
const meta={
dashboard:["لوحة المؤسسة","ملخص الأداء والحركة المالية","▦"],customers:["العملاء","إدارة حسابات العملاء وأرصدتهم","♙"],suppliers:["الموردون","إدارة الموردين والذمم الدائنة","♧"],products:["الأصناف والخدمات","إدارة الأصناف والأسعار والوحدات","▦"],warehouses:["المستودعات","إدارة مواقع التخزين","▤"],inventory:["المخزون","الأرصدة والكميات والتكلفة المتوسطة","▥"],sales:["المبيعات","فواتير البيع وحركة الإيرادات","↗"],purchases:["المشتريات","فواتير الشراء وتكلفة المخزون","↙"],sales_returns:["مردودات المبيعات","إرجاع المبيعات وربطها بالفواتير الأصلية","↩"],purchase_returns:["مردودات المشتريات","إرجاع المشتريات وربطها بالفواتير الأصلية","↪"],inventory_adjustments:["تسويات المخزون","الزيادة والنقص في أرصدة الأصناف","±"],inventory_transfers:["تحويلات المخزون","النقل بين المستودعات","⇄"],cash:["الصندوق والبنوك","الأرصدة النقدية والذمم المفتوحة","▣"],expenses:["المصروفات","تسجيل المصروفات وربطها بالحسابات","−"],employees:["الموظفون","ملفات الموظفين والأجور","♟"],payroll:["الرواتب","احتساب الرواتب وترحيلها وسدادها","▤"],production:["أوامر الإنتاج","استهلاك المواد واستلام المنتج التام","⚙"],bills_of_materials:["قوائم المواد","قوالب مكونات المنتجات المصنعة","☷"],chart_of_accounts:["دليل الحسابات","شجرة الحسابات المالية","≡"],journal_entries:["القيود اليومية","القيود المحاسبية والترحيل والعكس","≣"],financial_reports:["التقارير المالية","ميزان المراجعة والأرباح والمركز المالي","▧"],tax_codes:["الضرائب","إعداد رموز ونسب الضرائب وحسابات المدخلات والمخرجات","%"],exchange_rates:["أسعار الصرف","إدارة أسعار العملات مقابل العملة الأساسية","↔"],fiscal_periods:["الفترات المالية","فتح وإغلاق الفترات ومنع الترحيل في الفترات المغلقة","▣"],opening_balances:["الأرصدة الافتتاحية","إدخال أرصدة الحسابات والعملاء والموردين والصناديق والمخزون","◫"],settings:["إعدادات المؤسسة","بيانات المؤسسة والفترة والعملة","⚙"]};
function esc(v){return String(v===null||v===undefined?"—":v).replace(/[&<>"']/g,function(c){return {"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c];});}
function notice(msg,type){const n=$("notice");n.textContent=msg;n.className="notice show "+(type||"info");}
function clearNotice(){const n=$("notice");n.textContent="";n.className="notice";}
function fmt(v){if(v===null||v===undefined||v==="")return "—";if(typeof v==="boolean")return v?"نعم":"لا";if(typeof v==="number")return new Intl.NumberFormat("ar",{maximumFractionDigits:2}).format(v);return esc(v);}
function dt(v){if(!v)return "—";const d=new Date(v);return Number.isNaN(d.getTime())?esc(v):d.toLocaleDateString("ar");}
function label(k){return labels[k]||k;}
function status(v){const x=String(v||"");const cls=["pending","draft"].includes(x)?"pending":["suspended","closed","cancelled","expired"].includes(x)?"suspended":"";const names={active:"نشط",posted:"مرحّل",draft:"مسودة",pending:"قيد الانتظار",closed:"مغلق",paid:"مدفوع",unpaid:"غير مدفوع",partially_paid:"مدفوع جزئياً",expired:"منتهي"};return '<span class="status '+cls+'">'+esc(names[x]||x||"—")+'</span>';}
function renderTable(rows,cols){if(!rows||!rows.length)return '<div class="empty">لا توجد سجلات حالياً.</div>';if(!cols)cols=Object.keys(rows[0]).filter(k=>typeof rows[0][k]!=="object").slice(0,8);let h='<div class="table-wrap"><table><thead><tr>';cols.forEach(k=>h+='<th>'+esc(label(k))+'</th>');h+='</tr></thead><tbody>';rows.forEach(r=>{h+='<tr>';cols.forEach(k=>{let v=r[k];h+='<td>'+(k==="status"||k==="payment_status"?status(v):k.endsWith("_at")||k.endsWith("_date")?dt(v):k==="account_kind"?({cash:"صندوق نقدي",bank:"حساب بنكي",visa:"فيزا",wallet:"محفظة إلكترونية"}[v]||fmt(v)):fmt(v))+'</td>';});h+='</tr>';});return h+'</tbody></table></div>';}
async function getMemberships(user){
 const r=await db.rpc("oday_list_my_active_organizations");
 if(r.error)throw r.error;
 return (r.data||[]).map(m=>({
  organization:{id:m.organization_id,name:m.organization_name,status:m.organization_status,currency_code:m.currency_code,activity_type_id:m.activity_type_id,fiscal_year_start_month:m.fiscal_year_start_month},
  role:m.member_role,
  activity:{code:m.activity_code,name_ar:m.activity_name_ar},
  subscription:{status:m.subscription_status,payment_status:m.payment_status,starts_at:m.starts_at,expires_at:m.expires_at}
 }));
}
async function initialize(){const session=await db.auth.getSession();if(session.error)throw session.error;if(!session.data.session||!session.data.session.user){window.location.replace("index.html");return;}sessionUser=session.data.session.user;$("userEmail").textContent=sessionUser.email||"";validOrganizations=await getMemberships(sessionUser);if(!validOrganizations.length){$("pageTitle").textContent="الحساب غير مفعّل";$("pageDesc").textContent="يلزم أن تكون العضوية نشطة والاشتراك سارياً.";notice("لا توجد مؤسسة نشطة مرتبطة بهذا الحساب، أو أن الاشتراك غير مدفوع أو منتهي. راجع مالك المنصة.","error");return;}if(validOrganizations.length>1){$("orgSwitcher").classList.remove("hidden");$("orgSwitcher").innerHTML=validOrganizations.map((m,i)=>'<option value="'+i+'">'+esc(m.organization.name)+'</option>').join("");$("orgSwitcher").onchange=function(){selectOrganization(Number(this.value));};}await selectOrganization(0);}
async function selectOrganization(index){
 const m=validOrganizations[index];currentOrg=m.organization;currentOrg.default_currency_code=currentOrg.default_currency_code||currentOrg.currency_code;currentRole=m.role;currentActivity=m.activity;
 $("orgName").textContent=currentOrg.name;
 const pair=await Promise.all([
  db.from("organization_activities").select("activity_type_id,is_primary,status").eq("organization_id",currentOrg.id).eq("status","active"),
  db.from("activity_types").select("id,code,name_ar").eq("is_active",true).order("name_ar"),
  db.rpc("oday_get_current_activity",{p_organization_id:currentOrg.id})
 ]);
 for(const r of pair)if(r.error)throw r.error;
 const typeMap={};(pair[1].data||[]).forEach(a=>typeMap[a.id]=a);
 organizationActivities=(pair[0].data||[]).map(a=>Object.assign({},a,typeMap[a.activity_type_id]||{})).filter(a=>a.id||a.activity_type_id);
 const saved=pair[2].data&&pair[2].data[0]?pair[2].data[0].activity_type_id:null;
 selectedActivityId=saved||organizationActivities.find(a=>a.is_primary)?.activity_type_id||currentOrg.activity_type_id;
 if(!selectedActivityId)throw new Error("لا يوجد نشاط فعّال مرتبط بالمؤسسة.");
 await loadActivityContext(selectedActivityId,!saved);
}
async function loadActivityContext(activityId,persist){
 const selected=organizationActivities.find(a=>a.activity_type_id===activityId);
 if(!selected)throw new Error("النشاط المطلوب غير مفعّل لهذه المؤسسة.");
 if(persist){
  const saved=await db.rpc("oday_set_current_activity",{p_organization_id:currentOrg.id,p_activity_type_id:activityId});
  if(saved.error)throw saved.error;
 }
 selectedActivityId=activityId;
 currentActivity={id:selected.activity_type_id,code:selected.code,name_ar:selected.name_ar};
 $("activityLabel").textContent=currentActivity.name_ar||"نشاط المؤسسة";
 const pair=await Promise.all([
  db.from("branches").select("id,name,branch_code,is_active,activity_type_id,is_main").eq("organization_id",currentOrg.id).eq("activity_type_id",selectedActivityId).eq("is_active",true).order("is_main",{ascending:false}).order("name"),
  db.from("oday_organization_modules").select("module_code").eq("organization_id",currentOrg.id).eq("activity_type_id",selectedActivityId).eq("is_enabled",true),
  db.from("organization_settings").select("base_currency,decimal_places,fiscal_year_start_month,costing_method,allow_negative_stock").eq("organization_id",currentOrg.id).eq("activity_type_id",selectedActivityId).maybeSingle()
 ]);
 for(const result of pair)if(result.error)throw result.error;
 branches=pair[0].data||[];if(!branches.length)throw new Error("لا يوجد فرع نشط مرتبط بهذا النشاط. يلزم تجهيز فرع النشاط قبل استخدامه.");modules=[...new Set((pair[1].data||[]).map(x=>x.module_code))];
 currentOrg.currency_code=pair[2].data?.base_currency||currentOrg.default_currency_code||currentOrg.currency_code;
 currentActivity.settings=pair[2].data||null;
 const switcher=$("activitySwitcher");
 if(switcher){
  switcher.innerHTML=organizationActivities.map(a=>'<option value="'+esc(a.activity_type_id)+'">'+esc(a.name_ar||a.code||"نشاط")+(a.is_primary?" (أساسي)":"")+'</option>').join("");
  switcher.value=selectedActivityId;
  switcher.classList.toggle("hidden",organizationActivities.length<2);
  switcher.onchange=async function(){
   const requested=this.value,previous=selectedActivityId;
   try{await loadActivityContext(requested,true);}
   catch(error){
    let message=error.message||"تعذر تبديل النشاط.";
    if(previous&&previous!==requested){
     try{
      const rollback=await db.rpc("oday_set_current_activity",{p_organization_id:currentOrg.id,p_activity_type_id:previous});
      if(rollback.error)throw rollback.error;
      await loadActivityContext(previous,false);
      this.value=previous;
     }catch(rollbackError){
      this.value=selectedActivityId;
      message+=" تعذر استعادة النشاط السابق: "+(rollbackError.message||"خطأ غير معروف");
     }
    }else this.value=selectedActivityId;
    notice(message,"error");
   }
  };
 }
 activeModule="dashboard";renderNavigation();await loadModule();
}
function renderNavigation(){const order=["dashboard","customers","suppliers","products","warehouses","inventory","sales","purchases","sales_returns","purchase_returns","inventory_adjustments","inventory_transfers","cash","expenses","employees","payroll","production","bills_of_materials","chart_of_accounts","journal_entries","tax_codes","exchange_rates","fiscal_periods","opening_balances","financial_reports","settings"];const vis=order.filter(x=>x==="dashboard"||modules.includes(x));$("navigation").innerHTML=vis.map(x=>'<button class="nav '+(x===activeModule?"active":"")+'" data-module="'+x+'">'+(meta[x]?meta[x][2]:"•")+' '+(meta[x]?esc(meta[x][0]):x)+'</button>').join("");document.querySelectorAll("[data-module]").forEach(b=>b.onclick=function(){activeModule=this.dataset.module;document.querySelectorAll(".nav").forEach(n=>n.classList.toggle("active",n===this));loadModule();});}
function setPage(){const m=meta[activeModule]||["القسم","",""];$("pageTitle").textContent=m[0];$("pageDesc").textContent=m[1];}
async function countTable(table,filters){let q=db.from(table).select("id",{count:"exact",head:true}).eq("organization_id",currentOrg.id);(filters||[]).forEach(x=>q=q.eq(x[0],x[1]));if(["parties","products","chart_of_accounts","tax_codes","fiscal_periods","organization_settings","organization_currency_rates"].includes(table))q=q.eq("activity_type_id",selectedActivityId);if(["sales_invoices","purchase_bills","sales_returns","purchase_returns","expenses","cash_transactions","journal_entries","opening_balance_batches","payroll_runs","inventory_movements","inventory_adjustments","inventory_transfers","production_orders"].includes(table))q=branches.length?q.in("branch_id",branches.map(x=>x.id)):q.eq("branch_id","00000000-0000-0000-0000-000000000000");const r=await q;if(r.error)throw r.error;return r.count||0;}
async function renderDashboard(){const vals=await Promise.all([countTable("parties",[["party_type","customer"]]),countTable("parties",[["party_type","supplier"]]),countTable("products"),countTable("sales_invoices"),countTable("expenses")]);const cashPair=await Promise.all([db.from("cash_accounts").select("id").eq("organization_id",currentOrg.id).in("branch_id",branches.map(x=>x.id)).eq("is_active",true),db.from("oday_cash_account_balances").select("cash_account_id,balance").eq("organization_id",currentOrg.id)]);cashPair.forEach(x=>{if(x.error)throw x.error;});const activeCashIds=new Set((cashPair[0].data||[]).map(x=>x.id));const cashTotal=(cashPair[1].data||[]).filter(x=>activeCashIds.has(x.cash_account_id)).reduce((a,x)=>a+Number(x.balance||0),0);let h='<div class="stats">';[["العملاء",vals[0]],["الموردون",vals[1]],["الأصناف",vals[2]],["فواتير المبيعات",vals[3]]].forEach(x=>h+='<div class="stat"><small>'+x[0]+'</small><strong>'+fmt(x[1])+'</strong></div>');h+='</div><div class="stats">';[["المصروفات",vals[4]],["رصيد الصندوق والبنوك",cashTotal],["النشاط",currentActivity?currentActivity.name_ar:"—"],["العملة الأساسية",currentOrg.currency_code]].forEach(x=>h+='<div class="stat"><small>'+x[0]+'</small><strong>'+esc(x[1])+'</strong></div>');h+='</div><section class="panel"><div class="panel-head"><h3>الوصول السريع</h3></div><div class="toolbar">';["customers","suppliers","products","sales","purchases","inventory","cash","financial_reports"].filter(x=>modules.includes(x)).forEach(x=>h+='<button class="btn secondary" data-quick="'+x+'">'+esc(meta[x][0])+'</button>');h+='</div></section><section class="panel"><div class="panel-head"><h3>معلومات المؤسسة</h3></div><div class="form-grid"><div class="field"><label>المؤسسة</label><input readonly value="'+esc(currentOrg.name)+'"></div><div class="field"><label>النشاط المعتمد</label><input readonly value="'+esc(currentActivity?currentActivity.name_ar:"—")+'"></div><div class="field"><label>العملة الأساسية</label><input readonly value="'+esc(currentOrg.currency_code)+'"></div><div class="field"><label>دور المستخدم</label><input readonly value="'+esc(currentRole)+'"></div></div></section>';$("pageContent").innerHTML=h;document.querySelectorAll("[data-quick]").forEach(b=>b.onclick=function(){activeModule=this.dataset.quick;renderNavigation();loadModule();});const membership=validOrganizations.find(x=>x.organization.id===currentOrg.id),expires=membership?.subscription?.expires_at;if(expires){const days=Math.ceil((new Date(expires).getTime()-Date.now())/86400000);if(days<=30)notice(days<=7?"تنبيه: اشتراك المؤسسة ينتهي خلال "+days+" يوم. راجع مالك المنصة لتجديده.":"اشتراك المؤسسة يقترب من الانتهاء خلال "+days+" يوم.","info");}}
function canWrite(){return ["owner","admin","accountant"].includes(currentRole);}
function canAdministerOrg(){return ["owner","admin"].includes(currentRole);}
function renderDataPage(rows,cols,canAdd){tableRows=rows||[];const writable=canWrite();let h='<section class="panel"><div class="panel-head"><h3>'+esc(meta[activeModule][0])+'</h3><div class="toolbar"><input id="filterRows" placeholder="بحث في السجلات...">';if(canAdd&&writable)h+='<button class="btn" id="addRecordBtn">إضافة جديد</button>';h+='</div></div><div id="rowsTable">'+renderTable(tableRows,cols)+'</div></section>';$("pageContent").innerHTML=h;$("filterRows").oninput=function(){const q=this.value.toLowerCase();const filtered=tableRows.filter(r=>Object.values(r).some(v=>String(v??"").toLowerCase().includes(q)));$("rowsTable").innerHTML=renderTable(filtered,cols);};if(canAdd&&writable)$("addRecordBtn").onclick=function(){openCreateForm(activeModule);};}
async function renderSettingsPage(){
 const [settingsResult,activitiesResult,changeRequestsResult,activeActivitiesResult,additionRequestsResult]=await Promise.all([
  db.from("organization_settings").select("base_currency,decimal_places,fiscal_year_start_month,costing_method,allow_negative_stock").eq("organization_id",currentOrg.id).eq("activity_type_id",selectedActivityId).maybeSingle(),
  db.from("activity_types").select("id,code,name_ar").eq("is_active",true).order("name_ar"),
  db.from("organization_activity_requests").select("id,requested_activity_type_id,reason,status,review_notes,created_at,reviewed_at").eq("organization_id",currentOrg.id).order("created_at",{ascending:false}).limit(20),
  db.from("organization_activities").select("activity_type_id,status,is_primary,activated_at").eq("organization_id",currentOrg.id).eq("status","active").order("is_primary",{ascending:false}),
  db.from("organization_activity_addition_requests").select("id,requested_activity_type_id,reason,status,review_notes,created_at,reviewed_at").eq("organization_id",currentOrg.id).order("created_at",{ascending:false}).limit(20)
 ]);
 for(const result of [settingsResult,activitiesResult,changeRequestsResult,activeActivitiesResult,additionRequestsResult])if(result.error)throw result.error;
 const s=settingsResult.data||{};
 const activityMap={};
 (activitiesResult.data||[]).forEach(a=>activityMap[a.id]=a);
 const changeRequests=changeRequestsResult.data||[];
 const activeActivities=activeActivitiesResult.data||[];
 const primaryActivity=activeActivities.find(x=>x.is_primary);
 const primaryActivityName=primaryActivity?(activityMap[primaryActivity.activity_type_id]?.name_ar||"—"):"—";
 const additionRequests=additionRequestsResult.data||[];
 const activeIds=new Set(activeActivities.map(x=>x.activity_type_id));
 const pendingAdditionIds=new Set(additionRequests.filter(x=>x.status==="pending").map(x=>x.requested_activity_type_id));
 let h='<section class="panel"><div class="panel-head"><h3>إعدادات المؤسسة</h3></div><div class="form-grid">';
 h+='<div class="field"><label>النشاط الأساسي المعتمد</label><input readonly value="'+esc(primaryActivityName)+'"></div>';
 h+='<div class="field"><label>العملة الأساسية</label><input readonly value="'+esc(s.base_currency||currentOrg.currency_code||"—")+'"></div>';
 h+='<div class="field"><label>طريقة تقييم المخزون</label><input readonly value="'+esc(s.costing_method||"—")+'"></div>';
 h+='<div class="field"><label>بداية السنة المالية (الشهر)</label><input readonly value="'+esc(s.fiscal_year_start_month??"—")+'"></div>';
 h+='<div class="field"><label>السماح بالمخزون السالب</label><input readonly value="'+(s.allow_negative_stock?"نعم":"لا")+'"></div>';
 h+='</div></section>';

 h+='<section class="panel"><div class="panel-head"><h3>الأنشطة المفعّلة للمؤسسة</h3></div>';
 if(!activeActivities.length)h+='<div class="empty">سيظهر النشاط الأساسي هنا بعد تفعيل المؤسسة.</div>';
 else{
  h+='<div class="table-wrap"><table><thead><tr><th>النشاط</th><th>الصفة</th><th>تاريخ التفعيل</th></tr></thead><tbody>';
  activeActivities.forEach(x=>{const a=activityMap[x.activity_type_id];h+='<tr><td>'+esc(a?.name_ar||"نشاط غير متاح")+'</td><td>'+(x.is_primary?"النشاط الأساسي":"نشاط إضافي معتمد")+'</td><td>'+dt(x.activated_at)+'</td></tr>';});
  h+='</tbody></table></div>';
 }
 h+='</section>';

 h+='<section class="panel"><div class="panel-head"><h3>طلب تغيير النشاط الأساسي</h3></div>';
 if(currentRole!=="owner"){
  h+='<div class="empty">تقديم طلب تغيير النشاط الأساسي متاح لمالك المؤسسة فقط.</div>';
 }else{
  h+='<p class="muted">يظل النشاط الحالي فعالاً حتى يراجع مالك المنصة الطلب ويوافق عليه.</p>';
  const pending=changeRequests.some(x=>x.status==="pending");
  if(pending)h+='<div class="notice show info">لديك طلب تغيير للنشاط الأساسي قيد المراجعة.</div>';
  else{
   h+='<form id="activityRequestForm"><div class="form-grid"><div class="field"><label>النشاط الأساسي المطلوب</label><select id="requestedActivity" required><option value="">اختر النشاط</option>';
   (activitiesResult.data||[]).filter(a=>a.id!==currentOrg.activity_type_id).forEach(a=>{h+='<option value="'+esc(a.id)+'">'+esc(a.name_ar)+'</option>';});
   h+='</select></div><div class="field"><label>سبب التغيير</label><textarea id="activityRequestReason" required rows="3" placeholder="اشرح سبب تغيير النشاط الأساسي..."></textarea></div></div><button class="btn" type="submit">إرسال طلب تغيير النشاط</button></form>';
  }
 }
 h+='</section>';

 h+='<section class="panel"><div class="panel-head"><h3>طلب إضافة نشاط آخر</h3></div>';
 if(currentRole!=="owner"){
  h+='<div class="empty">طلب إضافة نشاط آخر متاح لمالك المؤسسة فقط.</div>';
 }else{
  h+='<p class="muted">يمكنك طلب إضافة نشاط تجاري آخر إلى المؤسسة. لن تظهر أقسام النشاط الإضافي إلا بعد موافقة مالك المنصة.</p>';
  h+='<form id="activityAdditionRequestForm"><div class="form-grid"><div class="field"><label>النشاط الإضافي المطلوب</label><select id="additionActivity" required><option value="">اختر النشاط</option>';
  (activitiesResult.data||[]).filter(a=>a.id!==currentOrg.activity_type_id&&!activeIds.has(a.id)&&!pendingAdditionIds.has(a.id)).forEach(a=>{h+='<option value="'+esc(a.id)+'">'+esc(a.name_ar)+'</option>';});
  h+='</select></div><div class="field"><label>سبب الإضافة</label><textarea id="additionReason" required rows="3" placeholder="اشرح سبب إضافة النشاط..."></textarea></div></div><button class="btn" type="submit">إرسال طلب إضافة النشاط</button></form>';
  if(!activitiesResult.data?.some(a=>a.id!==currentOrg.activity_type_id&&!activeIds.has(a.id)&&!pendingAdditionIds.has(a.id)))h+='<div class="empty">لا توجد أنشطة أخرى متاحة للطلب حالياً.</div>';
 }
 h+='</section>';

 h+='<section class="panel"><div class="panel-head"><h3>سجل طلبات الأنشطة</h3></div>';
 const allRequests=[
  ...changeRequests.map(x=>Object.assign({request_kind:"تغيير النشاط الأساسي"},x)),
  ...additionRequests.map(x=>Object.assign({request_kind:"إضافة نشاط"},x))
 ].sort((a,b)=>new Date(b.created_at)-new Date(a.created_at));
 if(!allRequests.length)h+='<div class="empty">لا توجد طلبات أنشطة.</div>';
 else{
  h+='<div class="table-wrap"><table><thead><tr><th>نوع الطلب</th><th>النشاط المطلوب</th><th>السبب</th><th>الحالة</th><th>ملاحظات المراجعة</th><th>تاريخ الطلب</th></tr></thead><tbody>';
  allRequests.forEach(r=>{const a=activityMap[r.requested_activity_type_id];const st={pending:"قيد المراجعة",approved:"تمت الموافقة",rejected:"مرفوض"}[r.status]||r.status;h+='<tr><td>'+r.request_kind+'</td><td>'+esc(a?.name_ar||"نشاط غير متاح")+'</td><td>'+esc(r.reason)+'</td><td>'+esc(st)+'</td><td>'+esc(r.review_notes||"—")+'</td><td>'+dt(r.created_at)+'</td></tr>';});
  h+='</tbody></table></div>';
 }
 h+='</section>';
 $("pageContent").innerHTML=h;

 const changeForm=$("activityRequestForm");
 if(changeForm)changeForm.onsubmit=async e=>{
  e.preventDefault();
  const button=changeForm.querySelector("button[type=submit]");
  button.disabled=true;
  try{
   const activityId=$("requestedActivity").value,reason=$("activityRequestReason").value.trim();
   if(!activityId||!reason)throw new Error("اختر النشاط واكتب سبب الطلب.");
   const result=await db.rpc("oday_request_activity_change",{p_organization_id:currentOrg.id,p_requested_activity_type_id:activityId,p_reason:reason});
   if(result.error)throw result.error;
   notice("تم إرسال طلب تغيير النشاط الأساسي للمراجعة.","success");
   await renderSettingsPage();
  }catch(error){notice(error.message||"تعذر إرسال الطلب.","error");button.disabled=false;}
 };

 const additionForm=$("activityAdditionRequestForm");
 if(additionForm)additionForm.onsubmit=async e=>{
  e.preventDefault();
  const button=additionForm.querySelector("button[type=submit]");
  button.disabled=true;
  try{
   const activityId=$("additionActivity").value,reason=$("additionReason").value.trim();
   if(!activityId||!reason)throw new Error("اختر النشاط واكتب سبب الإضافة.");
   const result=await db.rpc("oday_request_activity_addition",{p_organization_id:currentOrg.id,p_requested_activity_type_id:activityId,p_reason:reason});
   if(result.error)throw result.error;
   notice("تم إرسال طلب إضافة النشاط إلى مالك المنصة.","success");
   await renderSettingsPage();
  }catch(error){notice(error.message||"تعذر إرسال الطلب.","error");button.disabled=false;}
 };
}
async function loadModule(){clearNotice();setPage();$("pageContent").innerHTML='<section class="panel"><div class="empty">جارٍ تحميل البيانات...</div></section>';try{if(activeModule==="dashboard")return await renderDashboard();if(activeModule==="customers"||activeModule==="suppliers"){const k=activeModule==="customers"?"customer":"supplier";const pair=await Promise.all([db.from("parties").select("id,name,party_type,phone,email,tax_number,is_active,created_at").eq("organization_id",currentOrg.id).eq("activity_type_id",selectedActivityId).in("party_type",[k,"both"]).order("created_at",{ascending:false}).limit(150),db.from("oday_party_ledger_balances").select("*").eq("organization_id",currentOrg.id)]);if(pair[0].error)throw pair[0].error;if(pair[1].error)throw pair[1].error;const bm={};(pair[1].data||[]).forEach(x=>bm[x.party_id]=x);const rows=(pair[0].data||[]).map(p=>Object.assign({},p,{balance:k==="customer"?Number(bm[p.id]?.receivable_balance||0):Number(bm[p.id]?.payable_balance||0)}));return renderDataPage(rows,["name","party_type","phone","email","balance","tax_number","is_active"],true);}if(activeModule==="financial_reports")return renderReports();if(activeModule==="settings")return renderSettingsPage();const cfg={products:["products",["sku","barcode","name","product_type","unit_name","cost_price","sale_price","minimum_quantity","is_visible_in_pos","is_active"],true],warehouses:["warehouses",["name","code","branch_id","is_active"],true],inventory:["oday_inventory_stock_summary",["sku","product_name","quantity_on_hand","weighted_average_cost","inventory_value","minimum_quantity","below_minimum","is_visible_in_pos"],false],sales:["sales_invoices",["invoice_number","invoice_date","customer_id","payment_terms","currency_code","grand_total","status"],true],purchases:["purchase_bills",["bill_number","bill_date","supplier_id","payment_terms","currency_code","grand_total","status"],true],sales_returns:["sales_returns",["return_number","return_date","original_invoice_id","customer_id","grand_total","refund_method","status"],true],purchase_returns:["purchase_returns",["return_number","return_date","original_bill_id","supplier_id","grand_total","refund_method","status"],true],inventory_adjustments:["inventory_adjustments",["adjustment_number","adjustment_date","warehouse_id","reason","status"],true],inventory_transfers:["inventory_transfers",["transfer_number","transfer_date","source_warehouse_id","destination_warehouse_id","status"],true],cash:["oday_cash_account_balances",["code","name","account_kind","balance"],false],expenses:["expenses",["expense_number","expense_date","description","amount","tax_amount","currency_code","status"],true],employees:["employees",["full_name","phone","email","pay_basis","base_pay","hire_date","is_active"],true],production:["production_orders",["order_number","order_date","finished_product_id","output_quantity","total_cost","status"],true],bills_of_materials:["product_boms",["name","finished_product_id","version","is_active","created_at"],true],chart_of_accounts:["chart_of_accounts",["account_code","name_ar","account_type","normal_balance","is_group","is_active"],true],tax_codes:["tax_codes",["code","name_ar","rate","is_recoverable","sales_tax_account_id","purchase_tax_account_id","effective_from","effective_to","is_active"],true],exchange_rates:["organization_currency_rates",["currency_code","rate_date","rate_to_base","created_at"],true],journal_entries:["journal_entries",["entry_number","entry_date","reference","description","status"],true],payroll:["oday_payroll_payment_status",["period_start","period_end","total_net","paid_amount","outstanding_amount","payment_status"],false],settings:["organization_settings",["base_currency","fiscal_year_start_month","costing_method","allow_negative_stock","payroll_expense_account_id","payroll_payable_account_id"],false]};if(!cfg[activeModule]){notice("القسم غير متاح لهذا النشاط.","error");return;}const c=cfg[activeModule];let q=db.from(c[0]).select("*").eq("organization_id",currentOrg.id).limit(150);if(c[0]==="oday_inventory_stock_summary"){const pr=await db.from("products").select("id").eq("organization_id",currentOrg.id).eq("activity_type_id",selectedActivityId);if(pr.error)throw pr.error;const productIds=(pr.data||[]).map(x=>x.id);q=q.in("product_id",productIds.length?productIds:["00000000-0000-0000-0000-000000000000"]);}const branchScoped=["warehouses","cash_accounts","cash_transactions","expenses","employees","production_orders","sales_invoices","purchase_bills","sales_returns","purchase_returns","inventory_adjustments","inventory_transfers","journal_entries","payroll_runs","opening_balance_batches","inventory_movements"];if(branchScoped.includes(c[0])){if(!branches.length){q=q.eq("branch_id","00000000-0000-0000-0000-000000000000");}else q=q.in("branch_id",branches.map(b=>b.id));}if(c[0]==="organization_settings")q=q.limit(1);if(c[0]==="organization_currency_rates")q=q.eq("activity_type_id",selectedActivityId);const r=await q;if(r.error)throw r.error;
if(activeModule==="sales"||activeModule==="purchases")return renderInvoiceDataPage(r.data||[],activeModule);
if(activeModule==="products")return renderProductsPage(r.data||[]);
if(activeModule==="expenses")return renderExpenseDataPage(r.data||[]);
if(activeModule==="cash")return renderCashPage();
if(activeModule==="inventory_adjustments"||activeModule==="inventory_transfers")return renderInventoryDocs(r.data||[],activeModule);
if(activeModule==="production")return renderProductionPage(r.data||[]);
if(activeModule==="payroll")return renderPayrollPage();
if(activeModule==="journal_entries")return renderJournalPage();
if(activeModule==="fiscal_periods")return renderFiscalPeriodsPage();
if(activeModule==="opening_balances")return renderOpeningBalancesPage();
if(activeModule==="sales_returns"||activeModule==="purchase_returns")return renderReturnDataPage(r.data||[],activeModule);
renderDataPage(r.data||[],c[1],c[2]);}catch(e){notice(e.message||"تعذر تحميل القسم","error");$("pageContent").innerHTML='<section class="panel"><div class="empty">تعذر تحميل البيانات.</div></section>';}}
function openCreateForm(code){if(!canWrite()){notice("ليس لديك صلاحية إضافة السجلات في هذه المؤسسة.","error");return;}if(code==="customers"||code==="suppliers"){const kind=code==="customers"?"customer":"supplier";openModal(code==="customers"?"إضافة عميل":"إضافة مورد",[{name:"name",label:"الاسم",required:true},{name:"phone",label:"الهاتف"},{name:"email",label:"البريد الإلكتروني",type:"email"},{name:"tax_number",label:"الرقم الضريبي"},{name:"address",label:"العنوان",type:"textarea"}],async v=>{const r=await db.from("parties").insert({organization_id:currentOrg.id,activity_type_id:selectedActivityId,party_type:kind,name:v.name.trim(),phone:v.phone||null,email:v.email||null,tax_number:v.tax_number||null,address:v.address||null,is_active:true});if(r.error)throw r.error;});}else if(code==="products"){openModal("إضافة صنف",[{name:"name",label:"اسم الصنف",required:true},{name:"sku",label:"رمز الصنف"},{name:"barcode",label:"الباركود"},{name:"unit_name",label:"الوحدة",required:true},{name:"product_type",label:"نوع الصنف",type:"select",options:[["stock","مخزني"],["manufactured","مصنّع"],["service","خدمة"]]},{name:"cost_price",label:"تكلفة الوحدة",type:"number"},{name:"sale_price",label:"سعر البيع",type:"number"},{name:"minimum_quantity",label:"حد التنبيه",type:"number"},{name:"is_visible_in_pos",label:"إظهار في نقطة البيع",type:"checkbox",checked:true}],async v=>{const r=await db.from("products").insert({organization_id:currentOrg.id,activity_type_id:selectedActivityId,name:v.name.trim(),sku:v.sku||null,barcode:v.barcode||null,unit_name:v.unit_name||"قطعة",product_type:v.product_type,cost_price:Number(v.cost_price||0),sale_price:Number(v.sale_price||0),minimum_quantity:Number(v.minimum_quantity||0),is_visible_in_pos:v.is_visible_in_pos,is_active:true});if(r.error)throw r.error;});}else if(code==="employees"){if(!branches.length)throw new Error("أنشئ فرعاً للنشاط أولاً.");openModal("إضافة موظف",[{name:"full_name",label:"اسم الموظف",required:true},{name:"branch_id",label:"الفرع",type:"select",required:true,options:branches.map(b=>[b.id,b.name])},{name:"phone",label:"الهاتف"},{name:"email",label:"البريد الإلكتروني",type:"email"},{name:"hire_date",label:"تاريخ التعيين",type:"date"},{name:"pay_basis",label:"نظام الأجر",type:"select",options:[["monthly","شهري"],["weekly","أسبوعي"],["daily","يومي"],["hourly","بالساعة"]]},{name:"base_pay",label:"قيمة الأجر",type:"number",required:true}],async v=>{const r=await db.from("employees").insert({organization_id:currentOrg.id,branch_id:v.branch_id,full_name:v.full_name.trim(),phone:v.phone||null,email:v.email||null,hire_date:v.hire_date||null,pay_basis:v.pay_basis,base_pay:Number(v.base_pay),is_active:true});if(r.error)throw r.error;});}else if(code==="warehouses"){if(!branches.length)throw new Error("أنشئ فرعاً للنشاط أولاً.");openModal("إضافة مستودع",[{name:"name",label:"اسم المستودع",required:true},{name:"code",label:"رمز المستودع",required:true},{name:"branch_id",label:"الفرع",type:"select",required:true,options:branches.map(b=>[b.id,b.name])}],async v=>{const r=await db.from("warehouses").insert({organization_id:currentOrg.id,branch_id:v.branch_id,name:v.name.trim(),code:v.code.trim(),is_active:true});if(r.error)throw r.error;});}else if(code==="journal_entries"){openJournalForm();}
else if(code==="payroll"){openPayrollRunForm();}
else if(code==="production"){openProductionForm();}
else if(code==="bills_of_materials"){openBomForm();}
else if(code==="inventory_adjustments"){openInventoryAdjustmentForm();}
else if(code==="inventory_transfers"){openInventoryTransferForm();}
else if(code==="sales_returns"){openReturnForm("sales");}
else if(code==="purchase_returns"){openReturnForm("purchase");}
else if(code==="expenses"){openExpenseForm();}
else if(code==="sales"){openInvoiceForm("sales");}
else if(code==="purchases"){openInvoiceForm("purchases");}
}
function openModal(title,fields,submit){$("modalTitle").textContent=title;$("modalFields").innerHTML=fields.map(f=>{let c;if(f.type==="select")c='<select id="f_'+f.name+'" '+(f.required?"required":"")+'>'+f.options.map(o=>'<option value="'+esc(o[0])+'">'+esc(o[1])+'</option>').join("")+'</select>';else if(f.type==="textarea")c='<textarea id="f_'+f.name+'"></textarea>';else if(f.type==="checkbox")c='<input id="f_'+f.name+'" type="checkbox" '+(f.checked?"checked":"")+' style="width:auto;height:auto">';else c='<input id="f_'+f.name+'" type="'+(f.type||"text")+'" '+(f.required?"required":"")+'>';return '<div class="field"><label>'+esc(f.label)+'</label>'+c+'</div>';}).join("");$("modalNotice").className="notice";$("modal").classList.remove("hidden");$("modalForm").onsubmit=async e=>{e.preventDefault();$("modalSubmit").disabled=true;try{const v={};fields.forEach(f=>{const el=$("f_"+f.name);v[f.name]=f.type==="checkbox"?el.checked:el.value;});await submit(v);$("modal").classList.add("hidden");notice("تم حفظ السجل بنجاح.","success");await loadModule();}catch(err){$("modalNotice").textContent=err.message||"تعذر الحفظ";$("modalNotice").className="notice show error";}finally{$("modalSubmit").disabled=false;}};}

async function renderInvoiceDataPage(rows,kind){
 const title=kind==="sales"?"فواتير المبيعات":"فواتير المشتريات";
 let h='<section class="panel"><div class="panel-head"><h3>'+title+'</h3><div class="toolbar"><input id="filterRows" placeholder="بحث في الفواتير...">'+(canWrite()?'<button class="btn" id="addRecordBtn">فاتورة جديدة</button>':'')+'</div></div><div class="table-wrap"><table><thead><tr><th>الرقم</th><th>التاريخ</th><th>الطرف</th><th>نوع الدفع</th><th>العملة</th><th>الإجمالي</th><th>الحالة</th><th>الإجراء</th></tr></thead><tbody>';
 rows.forEach(r=>{
  h+='<tr><td>'+fmt(kind==="sales"?r.invoice_number:r.bill_number)+'</td><td>'+dt(kind==="sales"?r.invoice_date:r.bill_date)+'</td><td>'+fmt(kind==="sales"?r.customer_id:r.supplier_id)+'</td><td>'+esc(r.payment_terms)+'</td><td>'+esc(r.currency_code)+'</td><td>'+fmt(r.grand_total)+'</td><td>'+status(r.status)+'</td><td>'+(r.status==="draft"&&canWrite()?'<button class="btn small" data-post-invoice="'+r.id+'">ترحيل</button>':"—")+'</td></tr>';
 });
 h+='</tbody></table></div></section>';$("pageContent").innerHTML=h;
 if(canWrite())$("addRecordBtn").onclick=()=>openInvoiceForm(kind);
 $("filterRows").oninput=function(){const q=this.value.toLowerCase();Array.from(document.querySelectorAll("#pageContent tbody tr")).forEach(tr=>tr.style.display=tr.textContent.toLowerCase().includes(q)?"":"none");};
 document.querySelectorAll("[data-post-invoice]").forEach(b=>b.onclick=async()=>{b.disabled=true;try{const rpc=kind==="sales"?"oday_post_sales_invoice":"oday_post_purchase_bill";const arg=kind==="sales"?{p_invoice_id:b.dataset.postInvoice}:{p_bill_id:b.dataset.postInvoice};const r=await db.rpc(rpc,arg);if(r.error)throw r.error;notice("تم ترحيل الفاتورة وربطها بالقيد والمخزون.","success");await loadModule();}catch(e){notice(e.message||"تعذر ترحيل الفاتورة","error");b.disabled=false;}});
}
async function openInvoiceForm(kind){if(!canWrite()){notice("ليس لديك صلاحية تنفيذ هذا الإجراء في المؤسسة.","error");return;}
 const sales=kind==="sales";
 const dateField=sales?"invoice_date":"bill_date";
 const numberLabel=sales?"فاتورة مبيعات":"فاتورة مشتريات";
 const names=sales?["customer_id","العميل"]:["supplier_id","المورد"];
 const results=await Promise.all([
  db.from("parties").select("id,name,party_type").eq("organization_id",currentOrg.id).eq("activity_type_id",selectedActivityId).eq("is_active",true),
  db.from("products").select("id,name,product_type,sale_price,cost_price").eq("organization_id",currentOrg.id).eq("activity_type_id",selectedActivityId).eq("is_active",true),
  db.from("warehouses").select("id,name,branch_id").eq("organization_id",currentOrg.id).in("branch_id",branches.map(b=>b.id)).eq("is_active",true),
  db.from("cash_accounts").select("id,name,account_kind,branch_id").eq("organization_id",currentOrg.id).in("branch_id",branches.map(b=>b.id)).eq("is_active",true),
  db.from("tax_codes").select("id,code,name_ar,rate,is_recoverable").eq("organization_id",currentOrg.id).eq("activity_type_id",selectedActivityId).eq("is_active",true),
  db.from("organization_currency_rates").select("currency_code,rate_to_base").eq("organization_id",currentOrg.id).eq("activity_type_id",selectedActivityId).eq("rate_date",new Date().toISOString().slice(0,10))
 ]);
 results.forEach(x=>{if(x.error)throw x.error;});
 const parties=(results[0].data||[]).filter(p=>sales?["customer","both"].includes(p.party_type):["supplier","both"].includes(p.party_type));
 const products=results[1].data||[],allowedProducts=sales?products:products.filter(p=>p.product_type!=="service"),warehouses=results[2].data||[],cash=results[3].data||[],taxes=results[4].data||[],rates=results[5].data||[];
 if(!sales&&!parties.length)throw new Error("أضف مورداً قبل إنشاء فاتورة مشتريات.");
 if(!products.length)throw new Error("أضف الأصناف أولاً قبل إنشاء الفاتورة.");
 const currencyMap={};currencyMap[currentOrg.currency_code]=1;(rates||[]).forEach(r=>currencyMap[r.currency_code]=Number(r.rate_to_base));
 const currencyOptions=Object.keys(currencyMap).map(c=>'<option value="'+esc(c)+'" data-rate="'+currencyMap[c]+'">'+esc(c)+'</option>').join("");
 const partyOptions='<option value="">'+(sales?"بيع نقدي بدون عميل":"اختر المورد")+'</option>'+parties.map(p=>'<option value="'+p.id+'">'+esc(p.name)+'</option>').join("");
 const warehouseOptions='<option value="">اختر المستودع</option>'+warehouses.map(w=>'<option value="'+w.id+'">'+esc(w.name)+'</option>').join("");
 const cashOptions='<option value="">اختر الصندوق أو البنك</option>'+cash.map(c=>'<option value="'+c.id+'">'+esc(c.name)+" ("+esc(c.account_kind)+')</option>').join("");
 const taxOptions='<option value="">بدون ضريبة</option>'+taxes.map(t=>'<option value="'+t.id+'" data-rate="'+Number(t.rate)+'">'+esc(t.name_ar||t.code)+" ("+Number(t.rate)+'%)</option>').join("");
 const productOptions='<option value="">اختر الصنف</option>'+allowedProducts.map(p=>'<option value="'+p.id+'" data-kind="'+p.product_type+'" data-price="'+Number(sales?p.sale_price:p.cost_price)+'">'+esc(p.name)+'</option>').join("");
 $("modalTitle").textContent=numberLabel;
 $("modalFields").innerHTML=
 '<div class="form-grid">'+
 '<div class="field"><label>التاريخ</label><input id="invDate" type="date" required value="'+new Date().toISOString().slice(0,10)+'"></div>'+
 '<div class="field"><label>الفرع</label><select id="invBranch" required><option value="">اختر الفرع</option>'+branches.map((b,i)=>'<option value="'+b.id+'" '+(i===0?'selected':'')+'>'+esc(b.name)+'</option>').join("")+'</select></div>'+
 '<div class="field"><label>'+names[1]+'</label><select id="invParty" '+(sales?"":"required")+'>'+partyOptions+'</select></div>'+
 '<div class="field"><label>طريقة الدفع</label><select id="invTerms"><option value="cash">نقدي</option><option value="credit">آجل</option></select></div>'+
 '<div class="field"><label>العملة</label><select id="invCurrency">'+currencyOptions+'</select></div>'+
 '<div class="field"><label>سعر الصرف إلى العملة الأساسية</label><input id="invRate" type="number" step="0.0000000001" value="1" readonly></div>'+
 '<div class="field"><label>الصندوق / البنك</label><select id="invCash">'+cashOptions+'</select></div>'+
 '<div class="field" style="grid-column:1/-1"><label>ملاحظات</label><textarea id="invNotes"></textarea></div>'+
 '</div>'+
 '<div class="panel"><div class="panel-head"><h3>بنود الفاتورة</h3><button class="btn secondary small" type="button" id="addInvoiceLine">إضافة بند</button></div>'+
 '<div id="invoiceLines"></div><div id="invoiceTotals" class="empty">الإجماليات ستظهر بعد إضافة البنود.</div></div>'+
 '<div class="field"><label><input id="invPostNow" type="checkbox" style="width:auto;height:auto"> ترحيل الفاتورة مباشرة بعد الحفظ</label></div>';
 $("modalNotice").className="notice";$("modal").classList.remove("hidden");
 function refreshOpeningCashLines(){const available=cash.filter(x=>x.branch_id===$("obBranch").value);document.querySelectorAll(".obCash").forEach(el=>{const previous=el.value;el.innerHTML='<option value="">اختر الصندوق</option>'+available.map(x=>'<option value="'+x.id+'">'+esc(x.name)+'</option>').join("");if(available.some(x=>x.id===previous))el.value=previous;else if(available.length)el.value=available[0].id;});}
 function refreshOpeningWarehouseLines(){const available=warehouses.filter(x=>x.branch_id===$("obBranch").value);document.querySelectorAll(".obWarehouse").forEach(el=>{const previous=el.value;el.innerHTML='<option value="">اختر المستودع</option>'+available.map(x=>'<option value="'+x.id+'">'+esc(x.name)+'</option>').join("");if(available.some(x=>x.id===previous))el.value=previous;else if(available.length)el.value=available[0].id;});}
 $("obBranch").onchange=()=>{refreshOpeningCashLines();refreshOpeningWarehouseLines();};
 function addLine(){
  const wrap=document.createElement("div");wrap.className="form-grid invoice-line";wrap.style.cssText="padding:12px 0;border-bottom:1px solid var(--border)";
  wrap.innerHTML='<div class="field"><label>الصنف</label><select class="lineProduct">'+productOptions+'</select></div>'+
   '<div class="field"><label>المستودع</label><select class="lineWarehouse">'+warehouseOptions+'</select></div>'+
   '<div class="field"><label>الكمية</label><input class="lineQty" type="number" min="0.000001" step="0.000001" value="1"></div>'+
   '<div class="field"><label>'+(sales?"سعر البيع":"تكلفة الوحدة")+'</label><input class="linePrice" type="number" min="0" step="0.000001" value="0"></div>'+
   '<div class="field"><label>الخصم</label><input class="lineDiscount" type="number" min="0" step="0.000001" value="0"></div>'+
   '<div class="field"><label>الضريبة</label><select class="lineTax">'+taxOptions+'</select></div>'+
   '<div class="field"><label>الإجمالي قبل الضريبة</label><input class="lineTotal" readonly value="0"></div>'+
   '<div class="field"><label> </label><button type="button" class="btn danger small removeLine">حذف البند</button></div>';
  $("invoiceLines").appendChild(wrap);
  wrap.querySelector(".lineProduct").onchange=function(){const o=this.options[this.selectedIndex];wrap.querySelector(".linePrice").value=o.dataset.price||0;const service=o.dataset.kind==="service";wrap.querySelector(".lineWarehouse").disabled=service;recalc();};
  wrap.querySelectorAll("input,select").forEach(el=>el.addEventListener("input",recalc));
  wrap.querySelector(".removeLine").onclick=function(){wrap.remove();recalc();};
  recalc();
 }
 function recalc(){let subtotal=0,discount=0,tax=0;document.querySelectorAll(".invoice-line").forEach(row=>{const q=Number(row.querySelector(".lineQty").value||0),p=Number(row.querySelector(".linePrice").value||0),d=Number(row.querySelector(".lineDiscount").value||0),opt=row.querySelector(".lineTax").selectedOptions[0],rate=Number(opt?.dataset.rate||0),net=Math.max(0,q*p-d),t=net*rate/100;subtotal+=q*p;discount+=d;tax+=t;row.querySelector(".lineTotal").value=net.toFixed(2);});$("invoiceTotals").textContent="الإجمالي قبل الخصم: "+subtotal.toFixed(2)+" | الخصم: "+discount.toFixed(2)+" | الضريبة: "+tax.toFixed(2)+" | الإجمالي: "+(subtotal-discount+tax).toFixed(2);}
 $("addInvoiceLine").onclick=addLine;addLine();
 const refreshInvoiceCash=()=>filterCashSelect("invCash",cash,$("invBranch").value,"اختر الصندوق أو البنك");$("invBranch").onchange=refreshInvoiceCash;refreshInvoiceCash();
 $("invTerms").onchange=function(){$("invCash").disabled=this.value==="credit";if(this.value==="credit")$("invCash").value="";};
 $("invCurrency").onchange=function(){const o=this.selectedOptions[0];$("invRate").value=o.dataset.rate||1;};
 $("invCurrency").dispatchEvent(new Event("change"));
 async function refreshInvoiceRates(dateValue){
  const previous=$("invCurrency").value;
  const rr=await db.from("organization_currency_rates").select("currency_code,rate_to_base").eq("organization_id",currentOrg.id).eq("activity_type_id",selectedActivityId).eq("rate_date",dateValue);
  if(rr.error)throw rr.error;
  const map={};map[currentOrg.currency_code]=1;(rr.data||[]).forEach(x=>map[x.currency_code]=Number(x.rate_to_base));
  $("invCurrency").innerHTML=Object.keys(map).map(c=>'<option value="'+esc(c)+'" data-rate="'+map[c]+'">'+esc(c)+'</option>').join("");
  $("invCurrency").value=map[previous]!==undefined?previous:currentOrg.currency_code;
  $("invCurrency").dispatchEvent(new Event("change"));
 }
 $("invDate").onchange=()=>refreshInvoiceRates($("invDate").value).catch(e=>{$("modalNotice").textContent=e.message;$("modalNotice").className="notice show error";});
 $("modalForm").onsubmit=async function(e){
  e.preventDefault();$("modalSubmit").disabled=true;
  try{
   const terms=$("invTerms").value,party=$("invParty").value,currency=$("invCurrency").value,rate=Number($("invRate").value||0),cashId=$("invCash").value;
   if(!sales&&!party)throw new Error("اختر المورد.");
   if(terms==="credit"&&!party)throw new Error("الفاتورة الآجلة تتطلب تحديد الطرف.");
   if(terms==="cash"&&!cashId)throw new Error("الفاتورة النقدية تتطلب تحديد الصندوق أو البنك.");
   if(!rate||rate<=0)throw new Error("سعر الصرف غير صحيح.");
   const lines=[];let subtotal=0,discount=0,taxTotal=0;
   document.querySelectorAll(".invoice-line").forEach((row,i)=>{
    const product=row.querySelector(".lineProduct").value,qty=Number(row.querySelector(".lineQty").value||0),price=Number(row.querySelector(".linePrice").value||0),disc=Number(row.querySelector(".lineDiscount").value||0),warehouse=row.querySelector(".lineWarehouse").value||null,taxId=row.querySelector(".lineTax").value||null,taxOpt=row.querySelector(".lineTax").selectedOptions[0],taxRate=Number(taxOpt?.dataset.rate||0),prod=products.find(p=>p.id===product);
    if(!product||qty<=0||price<0||disc>qty*price)throw new Error("راجع الصنف والكمية والسعر والخصم في البنود.");
    if(prod.product_type!=="service"&&!warehouse)throw new Error("اختر المستودع لكل صنف مخزني.");
    if(taxRate>0&&!taxId)throw new Error("حدد رمز الضريبة للبند الخاضع للضريبة.");
    const net=Number((qty*price-disc).toFixed(6)),tax=Number((net*taxRate/100).toFixed(6));
    subtotal+=qty*price;discount+=disc;taxTotal+=tax;
    lines.push({organization_id:currentOrg.id,line_number:i+1,product_id:product,warehouse_id:prod.product_type==="service"?null:warehouse,quantity:qty,[sales?"unit_price":"unit_cost"]:price,discount:disc,tax_rate:taxRate,tax_code_id:taxId,line_total:net});
   });
   if(!lines.length)throw new Error("أضف بنداً واحداً على الأقل.");
   const total=Number((subtotal-discount+taxTotal).toFixed(6));
   const header={organization_id:currentOrg.id,branch_id:$("invBranch").value||null,[dateField]:$("invDate").value,[sales?"customer_id":"supplier_id"]:party||null,status:"draft",payment_terms:terms,currency_code:currency,exchange_rate:rate,subtotal:Number(subtotal.toFixed(6)),discount_total:Number(discount.toFixed(6)),tax_total:Number(taxTotal.toFixed(6)),grand_total:total,notes:$("invNotes").value||null,cash_account_id:terms==="cash"?cashId:null};
   const table=sales?"sales_invoices":"purchase_bills";
   const created=await db.from(table).insert(header).select("id").single();if(created.error)throw created.error;
   const lineTable=sales?"sales_invoice_lines":"purchase_bill_lines";
   const inserted=await db.from(lineTable).insert(lines.map(l=>Object.assign({},l,sales?{invoice_id:created.data.id}:{bill_id:created.data.id})));
   if(inserted.error)throw inserted.error;
   const post=$("invPostNow").checked;
   if(post){const rpc=sales?"oday_post_sales_invoice":"oday_post_purchase_bill",args=sales?{p_invoice_id:created.data.id}:{p_bill_id:created.data.id};const posted=await db.rpc(rpc,args);if(posted.error)throw posted.error;}
   $("modal").classList.add("hidden");notice(post?"تم حفظ الفاتورة وترحيلها محاسبياً.":"تم حفظ الفاتورة كمسودة.","success");await loadModule();
  }catch(err){$("modalNotice").textContent=err.message||"تعذر حفظ الفاتورة";$("modalNotice").className="notice show error";}
  finally{$("modalSubmit").disabled=false;}
 };
}


async function renderExpenseDataPage(rows){
 let h='<section class="panel"><div class="panel-head"><h3>المصروفات</h3><div class="toolbar"><input id="filterRows" placeholder="بحث في المصروفات...">'+(canWrite()?'<button class="btn" id="addRecordBtn">مصروف جديد</button>':'')+'</div></div><div class="table-wrap"><table><thead><tr><th>الرقم</th><th>التاريخ</th><th>البيان</th><th>المبلغ</th><th>الضريبة</th><th>العملة</th><th>الحالة</th><th>الإجراء</th></tr></thead><tbody>';
 rows.forEach(r=>{h+='<tr><td>'+fmt(r.expense_number)+'</td><td>'+dt(r.expense_date)+'</td><td>'+fmt(r.description)+'</td><td>'+fmt(r.amount)+'</td><td>'+fmt(r.tax_amount)+'</td><td>'+esc(r.currency_code)+'</td><td>'+status(r.status)+'</td><td>'+(r.status==="draft"&&canWrite()?'<button class="btn small" data-post-expense="'+r.id+'">ترحيل</button>':"—")+'</td></tr>';});
 h+='</tbody></table></div></section>';$("pageContent").innerHTML=h;
 if(canWrite())$("addRecordBtn").onclick=()=>openExpenseForm();
 $("filterRows").oninput=function(){const q=this.value.toLowerCase();Array.from(document.querySelectorAll("#pageContent tbody tr")).forEach(tr=>tr.style.display=tr.textContent.toLowerCase().includes(q)?"":"none");};
 document.querySelectorAll("[data-post-expense]").forEach(b=>b.onclick=async()=>{b.disabled=true;try{const r=await db.rpc("oday_post_expense",{p_expense_id:b.dataset.postExpense});if(r.error)throw r.error;notice("تم ترحيل المصروف وربطه بالقيد النقدي أو الذمم.","success");await loadModule();}catch(e){notice(e.message||"تعذر ترحيل المصروف","error");b.disabled=false;}});
}
async function openExpenseForm(){if(!canWrite()){notice("ليس لديك صلاحية تنفيذ هذا الإجراء في المؤسسة.","error");return;}
 const pair=await Promise.all([
  db.from("chart_of_accounts").select("id,account_code,name_ar").eq("organization_id",currentOrg.id).eq("activity_type_id",selectedActivityId).eq("account_type","expense").eq("is_active",true).eq("is_group",false).order("account_code"),
  db.from("chart_of_accounts").select("id,account_code,name_ar").eq("organization_id",currentOrg.id).eq("activity_type_id",selectedActivityId).eq("account_type","asset").like("account_code","14%").eq("is_active",true).eq("is_group",false).order("account_code"),
  db.from("cash_accounts").select("id,name,branch_id").eq("organization_id",currentOrg.id).in("branch_id",branches.map(b=>b.id)).eq("is_active",true),
  db.from("parties").select("id,name,party_type").eq("organization_id",currentOrg.id).eq("activity_type_id",selectedActivityId).eq("is_active",true).in("party_type",["supplier","both"])
 ]);
 pair.forEach(x=>{if(x.error)throw x.error;});
 const expenseAccounts=pair[0].data||[],taxAccounts=pair[1].data||[],cash=pair[2].data||[],suppliers=pair[3].data||[];
 if(!expenseAccounts.length)throw new Error("لا يوجد حساب مصروف نشط في دليل الحسابات.");
 const opt=(rows,field)=>'<option value="">اختر</option>'+rows.map(x=>'<option value="'+x.id+'">'+esc(x[field]||x.name_ar||x.name)+'</option>').join("");
 $("modalTitle").textContent="تسجيل مصروف";
 $("modalFields").innerHTML='<div class="form-grid">'+
 '<div class="field"><label>تاريخ المصروف</label><input id="expDate" type="date" value="'+new Date().toISOString().slice(0,10)+'" required></div>'+
 '<div class="field"><label>الفرع</label><select id="expBranch" required><option value="">اختر الفرع</option>'+branches.map((b,i)=>'<option value="'+b.id+'" '+(i===0?'selected':'')+'>'+esc(b.name)+'</option>').join("")+'</select></div>'+
 '<div class="field"><label>بيان المصروف</label><input id="expDesc" required></div>'+
 '<div class="field"><label>حساب المصروف</label><select id="expAccount" required>'+opt(expenseAccounts,"name_ar")+'</select></div>'+
 '<div class="field"><label>المبلغ قبل الضريبة</label><input id="expAmount" type="number" min="0.000001" step="0.000001" required></div>'+
 '<div class="field"><label>مبلغ الضريبة القابلة للاسترداد</label><input id="expTax" type="number" min="0" step="0.000001" value="0"></div>'+
 '<div class="field"><label>حساب ضريبة المدخلات</label><select id="expTaxAccount">'+opt(taxAccounts,"name_ar")+'</select></div>'+
 '<div class="field"><label>المورد (للمصروف الآجل)</label><select id="expSupplier">'+opt(suppliers,"name")+'</select></div>'+
 '<div class="field"><label>الصندوق / البنك (للمصروف النقدي)</label><select id="expCash">'+opt(cash,"name")+'</select></div>'+
 '<div class="field"><label>العملة</label><select id="expCurrency"><option value="'+esc(currentOrg.currency_code)+'" data-rate="1">'+esc(currentOrg.currency_code)+'</option></select></div>'+
 '<div class="field"><label>سعر الصرف</label><input id="expRate" type="number" step="0.0000000001" value="1" readonly></div>'+
 '</div>';
 $("modalNotice").className="notice";$("modal").classList.remove("hidden");
 const refreshExpenseCash=()=>filterCashSelect("expCash",cash,$("expBranch").value,"اختر الصندوق أو البنك");$("expBranch").onchange=refreshExpenseCash;refreshExpenseCash();
 async function ratesFor(dateValue){const r=await db.from("organization_currency_rates").select("currency_code,rate_to_base").eq("organization_id",currentOrg.id).eq("activity_type_id",selectedActivityId).eq("rate_date",dateValue);if(r.error)throw r.error;const map={};map[currentOrg.currency_code]=1;(r.data||[]).forEach(x=>map[x.currency_code]=Number(x.rate_to_base));$("expCurrency").innerHTML=Object.keys(map).map(c=>'<option value="'+esc(c)+'" data-rate="'+map[c]+'">'+esc(c)+'</option>').join("");$("expRate").value=$("expCurrency").selectedOptions[0].dataset.rate||1;}
 $("expDate").onchange=()=>ratesFor($("expDate").value).catch(e=>notice(e.message,"error"));
 $("expCurrency").onchange=()=>{$("expRate").value=$("expCurrency").selectedOptions[0].dataset.rate||1;};
 ratesFor($("expDate").value).catch(e=>{$("modalNotice").textContent=e.message;$("modalNotice").className="notice show error";});
 $("modalForm").onsubmit=async e=>{e.preventDefault();$("modalSubmit").disabled=true;try{const amount=Number($("expAmount").value),tax=Number($("expTax").value||0),cashId=$("expCash").value,supplier=$("expSupplier").value,taxAccount=$("expTaxAccount").value;if(amount<=0)throw new Error("أدخل مبلغاً صحيحاً.");if(!cashId&&!supplier)throw new Error("المصروف الآجل يتطلب تحديد المورد.");if(tax>0&&!taxAccount)throw new Error("حدد حساب ضريبة المدخلات.");const payload={organization_id:currentOrg.id,branch_id:$("expBranch").value||null,expense_date:$("expDate").value,description:$("expDesc").value.trim(),expense_account_id:$("expAccount").value,amount:amount,tax_amount:tax,tax_account_id:tax>0?taxAccount:null,party_id:supplier||null,cash_account_id:cashId||null,currency_code:$("expCurrency").value,exchange_rate:Number($("expRate").value||1),status:"draft"};const r=await db.from("expenses").insert(payload).select("id").single();if(r.error)throw r.error;$("modal").classList.add("hidden");notice("تم حفظ المصروف كمسودة.","success");await loadModule();}catch(err){$("modalNotice").textContent=err.message;$("modalNotice").className="notice show error";}finally{$("modalSubmit").disabled=false;}};
}


async function renderReturnDataPage(rows,kind){
 const sales=kind==="sales_returns",title=sales?"مردودات المبيعات":"مردودات المشتريات";
 let h='<section class="panel"><div class="panel-head"><h3>'+title+'</h3><div class="toolbar"><input id="filterRows" placeholder="بحث في المرتجعات...">'+(canWrite()?'<button class="btn" id="addRecordBtn">مرتجع جديد</button>':'')+'</div></div><div class="table-wrap"><table><thead><tr><th>رقم المرتجع</th><th>التاريخ</th><th>المستند الأصلي</th><th>الإجمالي</th><th>طريقة المعالجة</th><th>الحالة</th><th>الإجراء</th></tr></thead><tbody>';
 rows.forEach(r=>{h+='<tr><td>'+fmt(r.return_number)+'</td><td>'+dt(r.return_date)+'</td><td>'+esc((sales?r.original_invoice_id:r.original_bill_id)||"")+'</td><td>'+fmt(r.grand_total)+'</td><td>'+esc(r.refund_method)+'</td><td>'+status(r.status)+'</td><td>'+(r.status==="draft"&&canWrite()?'<button class="btn small" data-post-return="'+r.id+'">ترحيل</button>':"—")+'</td></tr>';});
 h+='</tbody></table></div></section>';$("pageContent").innerHTML=h;
 if(canWrite())$("addRecordBtn").onclick=()=>openReturnForm(sales?"sales":"purchase");
 $("filterRows").oninput=function(){const q=this.value.toLowerCase();Array.from(document.querySelectorAll("#pageContent tbody tr")).forEach(tr=>tr.style.display=tr.textContent.toLowerCase().includes(q)?"":"none");};
 document.querySelectorAll("[data-post-return]").forEach(b=>b.onclick=async()=>{b.disabled=true;try{const rpc=sales?"oday_post_sales_return":"oday_post_purchase_return";const r=await db.rpc(rpc,{p_return_id:b.dataset.postReturn});if(r.error)throw r.error;notice("تم ترحيل المرتجع وعكس أثره المحاسبي والمخزني.","success");await loadModule();}catch(e){notice(e.message||"تعذر ترحيل المرتجع","error");b.disabled=false;}});
}
async function openReturnForm(kind){if(!canWrite()){notice("ليس لديك صلاحية تنفيذ هذا الإجراء في المؤسسة.","error");return;}
 const sales=kind==="sales";
 const sourceTable=sales?"sales_invoices":"purchase_bills";
 const sourceLines=sales?"sales_invoice_lines":"purchase_bill_lines";
 const sourceIdField=sales?"invoice_id":"bill_id";
 const returnTable=sales?"sales_returns":"purchase_returns";
 const returnLines=sales?"sales_return_lines":"purchase_return_lines";
 const returnIdField=sales?"sales_return_id":"purchase_return_id";
 const originalLineField=sales?"original_invoice_line_id":"original_bill_line_id";
 const sourceNumber=sales?"invoice_number":"bill_number";
 const sourceDate=sales?"invoice_date":"bill_date";
 const partyField=sales?"customer_id":"supplier_id";
 const returnMethodOptions=sales?[["credit_note","إشعار دائن"],["cash","رد نقدي"]]:[["supplier_credit","إشعار مدين للمورد"],["cash","استرداد نقدي"]];
 const cashResult=await db.from("cash_accounts").select("id,name,branch_id").eq("organization_id",currentOrg.id).in("branch_id",branches.map(b=>b.id)).eq("is_active",true);if(cashResult.error)throw cashResult.error;const cash=cashResult.data||[];
 const sources=await db.from(sourceTable).select("*").eq("organization_id",currentOrg.id).in("branch_id",branches.map(b=>b.id)).in("status",["posted","partially_paid","paid"]).order(sourceDate,{ascending:false}).limit(100);if(sources.error)throw sources.error;
 if(!sources.data?.length)throw new Error("لا توجد فواتير مرحلة يمكن إرجاعها.");
 const sourceOptions='<option value="">اختر المستند الأصلي</option>'+sources.data.map(x=>'<option value="'+x.id+'">'+esc(x[sourceNumber])+" — "+dt(x[sourceDate])+" — "+fmt(x.grand_total)+'</option>').join("");
 $("modalTitle").textContent=sales?"إنشاء مرتجع مبيعات":"إنشاء مرتجع مشتريات";
 $("modalFields").innerHTML='<div class="form-grid">'+
 '<div class="field"><label>المستند الأصلي</label><select id="retSource" required>'+sourceOptions+'</select></div>'+
 '<div class="field"><label>تاريخ المرتجع</label><input id="retDate" type="date" value="'+new Date().toISOString().slice(0,10)+'" required></div>'+
 '<div class="field"><label>طريقة المعالجة</label><select id="retMethod">'+returnMethodOptions.map(x=>'<option value="'+x[0]+'">'+x[1]+'</option>').join("")+'</select></div>'+
 '<div class="field"><label>الصندوق / البنك (للرد النقدي)</label><select id="retCash"><option value="">اختر</option>'+cash.map(x=>'<option value="'+x.id+'">'+esc(x.name)+'</option>').join("")+'</select></div>'+
 '<div class="field" style="grid-column:1/-1"><label>ملاحظات</label><textarea id="retNotes"></textarea></div>'+
 '</div><div class="panel"><div class="panel-head"><h3>الأصناف القابلة للإرجاع</h3></div><div id="returnLines"><div class="empty">اختر الفاتورة الأصلية لتحميل بنودها.</div></div><div id="returnTotals" class="empty"></div></div>';
 $("modalNotice").className="notice";$("modal").classList.remove("hidden");
 let selectedSource=null,selectedLines=[];
 $("retMethod").onchange=()=>{$("retCash").disabled=$("retMethod").value!=="cash";if($("retMethod").value!=="cash")$("retCash").value="";};
 $("retMethod").dispatchEvent(new Event("change"));
 $("retSource").onchange=async()=>{
  const src=sources.data.find(x=>x.id===$("retSource").value);selectedSource=src;selectedLines=[];
  if(!src){filterCashSelect("retCash",cash,null,"اختر الصندوق أو البنك");$("returnLines").innerHTML='<div class="empty">اختر الفاتورة الأصلية.</div>';return;}
  filterCashSelect("retCash",cash,src.branch_id,"اختر الصندوق أو البنك");
  const q=await db.from(sourceLines).select("*").eq("organization_id",currentOrg.id).eq(sourceIdField,src.id).order("line_number");if(q.error)throw q.error;
  const used=await db.from(returnLines).select("original_"+(sales?"invoice":"bill")+"_line_id,quantity,"+returnIdField).eq("organization_id",currentOrg.id);if(used.error)throw used.error;
  const returns=await db.from(returnTable).select("id,status").eq("organization_id",currentOrg.id).eq("status","posted");if(returns.error)throw returns.error;
  const postedIds=new Set((returns.data||[]).map(x=>x.id));
  const usedMap={};(used.data||[]).forEach(x=>{if(postedIds.has(x[returnIdField]))usedMap[x["original_"+(sales?"invoice":"bill")+"_line_id"]]=(usedMap[x["original_"+(sales?"invoice":"bill")+"_line_id"]]||0)+Number(x.quantity);});
  const productIds=(q.data||[]).map(x=>x.product_id);const prods=await db.from("products").select("id,name,product_type").eq("organization_id",currentOrg.id).eq("activity_type_id",selectedActivityId).in("id",productIds);if(prods.error)throw prods.error;const pmap={};(prods.data||[]).forEach(p=>pmap[p.id]=p);
  selectedLines=(q.data||[]).map(x=>Object.assign({},x,{product:pmap[x.product_id],remaining:Math.max(0,Number(x.quantity)-(usedMap[x.id]||0))})).filter(x=>x.remaining>0);
  if(!selectedLines.length){$("returnLines").innerHTML='<div class="empty">لا توجد كميات متبقية للإرجاع في هذه الفاتورة.</div>';return;}
  let h='<div class="table-wrap"><table><thead><tr><th>الصنف</th><th>الكمية الأصلية</th><th>المعاد سابقاً</th><th>المتاح للإرجاع</th><th>كمية الإرجاع</th></tr></thead><tbody>';
  selectedLines.forEach((l,i)=>{h+='<tr><td>'+esc(l.product?.name||l.product_id)+'</td><td>'+fmt(l.quantity)+'</td><td>'+fmt(Number(l.quantity)-l.remaining)+'</td><td>'+fmt(l.remaining)+'</td><td><input type="number" class="returnQty" data-index="'+i+'" min="0" max="'+l.remaining+'" step="0.000001" value="0" style="width:110px"></td></tr>';});
  h+='</tbody></table></div>';$("returnLines").innerHTML=h;
  document.querySelectorAll(".returnQty").forEach(x=>x.oninput=calcReturnTotals);calcReturnTotals();
 };
 function calcReturnTotals(){let sub=0,disc=0,tax=0;document.querySelectorAll(".returnQty").forEach(el=>{const l=selectedLines[Number(el.dataset.index)],q=Math.min(Number(el.value||0),l.remaining);const d=l.quantity?Number(l.discount||0)*q/Number(l.quantity):0;const net=Math.max(0,q*(sales?Number(l.unit_price):Number(l.unit_cost))-d);sub+=q*(sales?Number(l.unit_price):Number(l.unit_cost));disc+=d;tax+=net*Number(l.tax_rate||0)/100;});$("returnTotals").textContent="قبل الخصم: "+sub.toFixed(2)+" | الخصم: "+disc.toFixed(2)+" | الضريبة: "+tax.toFixed(2)+" | الإجمالي: "+(sub-disc+tax).toFixed(2);}
 $("modalForm").onsubmit=async e=>{
  e.preventDefault();$("modalSubmit").disabled=true;
  try{
   if(!selectedSource)throw new Error("اختر المستند الأصلي.");
   const method=$("retMethod").value,cashId=$("retCash").value;if(method==="cash"&&!cashId)throw new Error("اختر الصندوق أو البنك للرد النقدي.");
   const chosen=[];document.querySelectorAll(".returnQty").forEach(el=>{const l=selectedLines[Number(el.dataset.index)],q=Number(el.value||0);if(q>0){if(q>l.remaining)throw new Error("كمية الإرجاع أكبر من الكمية المتبقية.");const discount=Number((Number(l.discount||0)*q/Number(l.quantity)).toFixed(6));const unit=sales?Number(l.unit_price):Number(l.unit_cost);const net=Number((q*unit-discount).toFixed(6));chosen.push({organization_id:currentOrg.id,[returnIdField]:"",[originalLineField]:l.id,product_id:l.product_id,warehouse_id:l.warehouse_id||null,line_number:chosen.length+1,quantity:q,[sales?"unit_price":"unit_cost"]:unit,discount:discount,tax_rate:Number(l.tax_rate||0),tax_code_id:l.tax_code_id||null,line_total:net});}});
   if(!chosen.length)throw new Error("أدخل كمية واحدة على الأقل للإرجاع.");
   const subtotal=chosen.reduce((a,l)=>a+l.quantity*(sales?l.unit_price:l.unit_cost),0),discount=chosen.reduce((a,l)=>a+l.discount,0),tax=chosen.reduce((a,l)=>a+l.line_total*l.tax_rate/100,0),total=subtotal-discount+tax;
   const header={organization_id:currentOrg.id,branch_id:selectedSource.branch_id||null,[sales?"original_invoice_id":"original_bill_id"]:selectedSource.id,[sales?"customer_id":"supplier_id"]:selectedSource[partyField],[sales?"return_date":"return_date"]:$("retDate").value,refund_method:method,cash_account_id:method==="cash"?cashId:null,currency_code:selectedSource.currency_code,exchange_rate:selectedSource.exchange_rate,subtotal:Number(subtotal.toFixed(6)),discount_total:Number(discount.toFixed(6)),tax_total:Number(tax.toFixed(6)),grand_total:Number(total.toFixed(6)),status:"draft",notes:$("retNotes").value||null};
   header.return_date=$("retDate").value;
   const created=await db.from(returnTable).insert(header).select("id").single();if(created.error)throw created.error;
   const linePayload=chosen.map(l=>{const x=Object.assign({},l);delete x[""];x[returnIdField]=created.data.id;return x;});
   const ins=await db.from(returnLines).insert(linePayload);if(ins.error)throw ins.error;
   $("modal").classList.add("hidden");notice("تم حفظ المرتجع كمسودة.","success");await loadModule();
  }catch(err){$("modalNotice").textContent=err.message||"تعذر حفظ المرتجع";$("modalNotice").className="notice show error";}
  finally{$("modalSubmit").disabled=false;}
 };
}


async function renderCashPage(){
 const pair=await Promise.all([
  db.from("oday_cash_account_balances").select("*").eq("organization_id",currentOrg.id),
  db.from("oday_party_open_items").select("*").eq("organization_id",currentOrg.id).in("branch_id",branches.map(b=>b.id)).gt("open_amount",0).limit(150),
  db.from("cash_transactions").select("id,transaction_date,transaction_type,reference,description,amount,currency_code,status,party_id").eq("organization_id",currentOrg.id).in("branch_id",branches.map(b=>b.id)).order("transaction_date",{ascending:false}).limit(60),
  db.from("cash_accounts").select("id").eq("organization_id",currentOrg.id).in("branch_id",branches.map(b=>b.id)).eq("is_active",true)
 ]);
 pair.forEach(x=>{if(x.error)throw x.error;});
 const activeCashIds=new Set((pair[3].data||[]).map(x=>x.id));
 const balances=(pair[0].data||[]).filter(x=>activeCashIds.has(x.cash_account_id)),items=pair[1].data||[],txs=pair[2].data||[];
 let h='<section class="panel"><div class="panel-head"><h3>الصندوق والبنوك</h3><div class="toolbar">'+(canWrite()?'<button class="btn" id="newReceipt">سند قبض</button><button class="btn secondary" id="newPayment">سند صرف</button><button class="btn secondary" id="newTransfer">تحويل بين الحسابات</button><button class="btn secondary" id="newCashAccount">إضافة صندوق / بنك</button>':'')+'</div></div><div class="toolbar cash-kind-filters"><button class="btn secondary small" data-cash-kind="all">كل الحسابات</button><button class="btn secondary small" data-cash-kind="cash">الصناديق</button><button class="btn secondary small" data-cash-kind="bank">البنوك</button><button class="btn secondary small" data-cash-kind="visa">الفيزا</button><button class="btn secondary small" data-cash-kind="wallet">المحافظ</button></div><div id="cashAccountsTable">'+renderTable(balances,["code","name","account_kind","balance"])+'</div></section>';
 h+='<section class="panel"><div class="panel-head"><h3>الذمم المفتوحة</h3><span class="status pending">'+items.length+' مستند</span></div>'+renderTable(items,["item_type","document_number","document_date","party_id","currency_code","document_total","allocated_total","returned_total","open_amount"])+'</section>';
 h+='<section class="panel"><div class="panel-head"><h3>آخر الحركات النقدية</h3></div>'+renderTable(txs,["reference","transaction_date","transaction_type","description","amount","currency_code","status"])+'</section>';
 $("pageContent").innerHTML=h;
 document.querySelectorAll("[data-cash-kind]").forEach(b=>b.onclick=function(){const kind=this.dataset.cashKind;const filtered=kind==="all"?balances:balances.filter(x=>x.account_kind===kind);$("cashAccountsTable").innerHTML=renderTable(filtered,["code","name","account_kind","balance"]);});
 if(canWrite()){$("newReceipt").onclick=()=>openCashVoucher("receipt");$("newPayment").onclick=()=>openCashVoucher("payment");$("newTransfer").onclick=()=>openCashTransfer();$("newCashAccount").onclick=()=>openCashAccountForm();}
}
async function openCashVoucher(type){if(!canWrite()){notice("ليس لديك صلاحية تنفيذ هذا الإجراء في المؤسسة.","error");return;}
 const receipt=type==="receipt";
 const pair=await Promise.all([
  db.from("cash_accounts").select("id,name,branch_id").eq("organization_id",currentOrg.id).in("branch_id",branches.map(b=>b.id)).eq("is_active",true),
  db.from("parties").select("id,name,party_type,receivable_account_id,payable_account_id").eq("organization_id",currentOrg.id).eq("activity_type_id",selectedActivityId).eq("is_active",true).in("party_type",receipt?["customer","both"]:["supplier","both"]),
  db.from("chart_of_accounts").select("id,account_code,name_ar,account_type").eq("organization_id",currentOrg.id).eq("activity_type_id",selectedActivityId).eq("is_active",true).eq("is_group",false).order("account_code")
 ]);
 pair.forEach(x=>{if(x.error)throw x.error;});
 const cash=pair[0].data||[],parties=pair[1].data||[],accounts=pair[2].data||[];
 if(!cash.length)throw new Error("أنشئ صندوقاً أو حساباً بنكياً أولاً.");
 const partyOptions='<option value="">بدون طرف — حركة على حساب عام</option>'+parties.map(p=>'<option value="'+p.id+'">'+esc(p.name)+'</option>').join("");
 const cashOptions=cash.map(c=>'<option value="'+c.id+'">'+esc(c.name)+'</option>').join("");
 const controlIds=new Set(parties.flatMap(p=>[p.receivable_account_id,p.payable_account_id].filter(Boolean)));const generalAccounts=accounts.filter(a=>!controlIds.has(a.id)&&!["1200","2110"].includes(a.account_code));const accountOptions='<option value="">اختر الحساب المقابل</option>'+generalAccounts.map(a=>'<option value="'+a.id+'">'+esc(a.account_code+" — "+a.name_ar)+'</option>').join("");
 $("modalTitle").textContent=receipt?"سند قبض":"سند صرف";
 $("modalFields").innerHTML='<div class="form-grid">'+
 '<div class="field"><label>التاريخ</label><input id="cashDate" type="date" value="'+new Date().toISOString().slice(0,10)+'" required></div>'+
 '<div class="field"><label>الفرع</label><select id="cashBranch" required><option value="">اختر الفرع</option>'+branches.map((b,i)=>'<option value="'+b.id+'" '+(i===0?'selected':'')+'>'+esc(b.name)+'</option>').join("")+'</select></div>'+
 '<div class="field"><label>الصندوق / البنك</label><select id="cashAccount">'+cashOptions+'</select></div>'+
 '<div class="field"><label>الطرف</label><select id="cashParty">'+partyOptions+'</select></div>'+
 '<div class="field"><label>المبلغ</label><input id="cashAmount" type="number" min="0.000001" step="0.000001" required></div>'+
 '<div class="field"><label>العملة</label><select id="cashCurrency"><option value="'+esc(currentOrg.currency_code)+'" data-rate="1">'+esc(currentOrg.currency_code)+'</option></select></div>'+
 '<div class="field"><label>سعر الصرف</label><input id="cashRate" type="number" step="0.0000000001" value="1" readonly></div>'+
 '<div class="field"><label>الحساب المقابل (للحركة العامة)</label><select id="cashCounter">'+accountOptions+'</select></div>'+
 '<div class="field" style="grid-column:1/-1"><label>البيان</label><input id="cashDescription"></div></div>'+
 '<div class="panel" id="allocationPanel"><div class="panel-head"><h3>تخصيص السند على الفواتير والذمم</h3></div><div id="allocationList" class="empty">اختر الطرف لتحميل الذمم المفتوحة.</div></div>';
 $("modalNotice").className="notice";$("modal").classList.remove("hidden");
 const refreshCashVoucherAccounts=()=>filterCashSelect("cashAccount",cash,$("cashBranch").value,"اختر الصندوق أو البنك");$("cashBranch").onchange=refreshCashVoucherAccounts;refreshCashVoucherAccounts();
 let openItems=[];
 async function refreshRates(dateValue){const rr=await db.from("organization_currency_rates").select("currency_code,rate_to_base").eq("organization_id",currentOrg.id).eq("activity_type_id",selectedActivityId).eq("rate_date",dateValue);if(rr.error)throw rr.error;const map={};map[currentOrg.currency_code]=1;(rr.data||[]).forEach(x=>map[x.currency_code]=Number(x.rate_to_base));$("cashCurrency").innerHTML=Object.keys(map).map(c=>'<option value="'+esc(c)+'" data-rate="'+map[c]+'">'+esc(c)+'</option>').join("");$("cashRate").value=$("cashCurrency").selectedOptions[0].dataset.rate||1;}
 $("cashDate").onchange=()=>refreshRates($("cashDate").value).catch(e=>notice(e.message,"error"));$("cashCurrency").onchange=()=>$("cashRate").value=$("cashCurrency").selectedOptions[0].dataset.rate||1;refreshRates($("cashDate").value).catch(e=>{$("modalNotice").textContent=e.message;$("modalNotice").className="notice show error";});
 $("cashParty").onchange=async()=>{
  const id=$("cashParty").value;openItems=[];
  if(!id){$("allocationPanel").classList.add("hidden");$("cashCounter").disabled=false;return;}
  $("allocationPanel").classList.remove("hidden");$("cashCounter").disabled=true;$("cashCounter").value="";
  const r=await db.from("oday_party_open_items").select("*").eq("organization_id",currentOrg.id).eq("party_id",id).eq("item_type",receipt?"receivable":"payable").gt("open_amount",0).order("document_date");
  if(r.error){$("allocationList").textContent=r.error.message;return;}
  openItems=r.data||[];
  if(!openItems.length){$("allocationList").innerHTML='<div class="empty">لا توجد ذمم مفتوحة لهذا الطرف. السندات المقدمة غير المدعومة لا تُسجل على حساب العملاء أو الموردين.</div>';return;}
  let h='<div class="table-wrap"><table><thead><tr><th>تحديد</th><th>المستند</th><th>التاريخ</th><th>العملة</th><th>المتبقي</th><th>المبلغ المخصص</th></tr></thead><tbody>';
  openItems.forEach((x,i)=>{h+='<tr><td><input type="checkbox" class="allocCheck" data-i="'+i+'" style="width:auto;height:auto"></td><td>'+esc(x.document_number)+'</td><td>'+dt(x.document_date)+'</td><td>'+esc(x.currency_code)+'</td><td>'+fmt(x.open_amount)+'</td><td><input class="allocAmount" data-i="'+i+'" type="number" min="0" max="'+x.open_amount+'" step="0.000001" value="0" style="width:120px"></td></tr>';});
  h+='</tbody></table></div><div class="empty" id="allocationSum">إجمالي التخصيص: 0</div>';$("allocationList").innerHTML=h;
  document.querySelectorAll(".allocCheck,.allocAmount").forEach(el=>el.addEventListener("change",calcAllocationSum));document.querySelectorAll(".allocAmount").forEach(el=>el.addEventListener("input",calcAllocationSum));
 };
 function calcAllocationSum(){let sum=0;document.querySelectorAll(".allocAmount").forEach(el=>{const i=Number(el.dataset.i),checked=document.querySelector('.allocCheck[data-i="'+i+'"]').checked;if(checked)sum+=Number(el.value||0);});$("allocationSum").textContent="إجمالي التخصيص: "+sum.toFixed(2);}
 $("modalForm").onsubmit=async e=>{
  e.preventDefault();$("modalSubmit").disabled=true;
  try{
   const party=$("cashParty").value,currency=$("cashCurrency").value,rate=Number($("cashRate").value||0),amount=Number($("cashAmount").value),counter=$("cashCounter").value;
   if(amount<=0||!rate)throw new Error("تحقق من المبلغ وسعر الصرف.");
   const payload={organization_id:currentOrg.id,branch_id:$("cashBranch").value||null,cash_account_id:$("cashAccount").value,transaction_date:$("cashDate").value,transaction_type:type,amount:amount,description:$("cashDescription").value||null,currency_code:currency,exchange_rate:rate,status:"draft",party_id:party||null,counter_account_id:party?null:(counter||null)};
   if(!party&&!counter)throw new Error("اختر الحساب المقابل للحركة العامة.");
   let prepared=[];
   if(party){
    for(const el of document.querySelectorAll(".allocAmount")){
     const i=Number(el.dataset.i),checked=document.querySelector('.allocCheck[data-i="'+i+'"]').checked;
     if(checked){
      const x=openItems[i],allocated=Number(el.value||0);
      if(x.currency_code!==currency)throw new Error("عملة السند يجب أن تطابق عملة كل مستند مخصص.");
      if(allocated<=0||allocated>Number(x.open_amount))throw new Error("أدخل مبلغ تخصيص صحيحاً ضمن الرصيد المفتوح.");
      const a={organization_id:currentOrg.id,allocated_amount:allocated};
      if(x.document_number.startsWith("OPEN-"))a.opening_balance_line_id=x.source_document_id;
      else if(receipt)a.sales_invoice_id=x.source_document_id;
      else if(await isPurchaseBill(x.source_document_id))a.purchase_bill_id=x.source_document_id;
      else a.expense_id=x.source_document_id;
      prepared.push(a);
     }
    }
    if(!prepared.length)throw new Error("حدد مستنداً واحداً على الأقل لتخصيص السند.");
    const sum=prepared.reduce((a,x)=>a+x.allocated_amount,0);
    if(Math.abs(sum-amount)>0.00001)throw new Error("مجموع التخصيص يجب أن يساوي مبلغ السند.");
   }else if(!counter)throw new Error("اختر الحساب المقابل للحركة العامة.");
   const created=await db.from("cash_transactions").insert(payload).select("id").single();if(created.error)throw created.error;
   if(party){
    const allocations=prepared.map(a=>Object.assign({},a,{cash_transaction_id:created.data.id}));
    const ins=await db.from("cash_transaction_allocations").insert(allocations);if(ins.error)throw ins.error;
    const posted=await db.rpc("oday_post_allocated_cash_transaction",{p_transaction_id:created.data.id});if(posted.error)throw posted.error;
   }else{
    const posted=await db.rpc("oday_post_cash_transaction",{p_transaction_id:created.data.id});if(posted.error)throw posted.error;
   }
   $("modal").classList.add("hidden");notice("تم ترحيل السند وربطه بالقيد المحاسبي.","success");await loadModule();
  }catch(err){$("modalNotice").textContent=err.message||"تعذر ترحيل السند";$("modalNotice").className="notice show error";}
  finally{$("modalSubmit").disabled=false;}
 };
}
async function isPurchaseBill(id){const r=await db.from("purchase_bills").select("id").eq("organization_id",currentOrg.id).eq("id",id).maybeSingle();if(r.error)throw r.error;return !!r.data;}
async function openCashTransfer(){if(!canWrite()){notice("ليس لديك صلاحية تنفيذ هذا الإجراء في المؤسسة.","error");return;}
 const r=await db.from("cash_accounts").select("id,name,branch_id").eq("organization_id",currentOrg.id).in("branch_id",branches.map(b=>b.id)).eq("is_active",true);if(r.error)throw r.error;const accounts=r.data||[];if(accounts.length<2)throw new Error("يلزم وجود حسابين نقديين أو بنكيين على الأقل للتحويل.");
 const options=accounts.map(x=>'<option value="'+x.id+'">'+esc(x.name)+'</option>').join("");
 $("modalTitle").textContent="تحويل بين الصناديق والبنوك";
 $("modalFields").innerHTML='<div class="form-grid"><div class="field"><label>التاريخ</label><input id="trDate" type="date" value="'+new Date().toISOString().slice(0,10)+'"></div><div class="field"><label>الفرع</label><select id="trBranch" required><option value="">اختر الفرع</option>'+branches.map((b,i)=>'<option value="'+b.id+'" '+(i===0?'selected':'')+'>'+esc(b.name)+'</option>').join("")+'</select></div><div class="field"><label>من حساب</label><select id="trFrom">'+options+'</select></div><div class="field"><label>إلى حساب</label><select id="trTo">'+options+'</select></div><div class="field"><label>المبلغ بالعملة الأساسية</label><input id="trAmount" type="number" min="0.000001" step="0.000001"></div><div class="field" style="grid-column:1/-1"><label>البيان</label><input id="trDesc"></div></div>';
 $("modalNotice").className="notice";$("modal").classList.remove("hidden");
 const refreshTransferAccounts=()=>{const available=accounts.filter(x=>x.branch_id===$("trBranch").value);filterCashSelect("trFrom",accounts,$("trBranch").value,"اختر الحساب المصدر");filterCashSelect("trTo",accounts,$("trBranch").value,"اختر الحساب الوجهة");const invalid=available.length<2;$("trFrom").disabled=invalid;$("trTo").disabled=invalid;$("modalNotice").textContent=invalid?"يتطلب التحويل وجود حسابين نقديين نشطين في الفرع نفسه.":"";$("modalNotice").className=invalid?"notice show error":"notice";};$("trBranch").onchange=refreshTransferAccounts;refreshTransferAccounts();
 $("modalForm").onsubmit=async e=>{e.preventDefault();$("modalSubmit").disabled=true;try{const from=$("trFrom").value,to=$("trTo").value,amount=Number($("trAmount").value);if(from===to)throw new Error("يجب اختيار حسابين مختلفين.");if(amount<=0)throw new Error("أدخل مبلغاً صحيحاً.");const r=await db.rpc("oday_post_cash_transfer",{p_organization_id:currentOrg.id,p_branch_id:$("trBranch").value,p_from_cash_account_id:from,p_to_cash_account_id:to,p_transfer_date:$("trDate").value,p_amount:amount,p_description:$("trDesc").value||null});if(r.error)throw r.error;$("modal").classList.add("hidden");notice("تم تنفيذ التحويل بين الحسابين.","success");await loadModule();}catch(err){$("modalNotice").textContent=err.message;$("modalNotice").className="notice show error";}finally{$("modalSubmit").disabled=false;}};
}


async function renderInventoryDocs(rows,kind){
 const adj=kind==="inventory_adjustments",title=adj?"تسويات المخزون":"تحويلات المخزون";
 let h='<section class="panel"><div class="panel-head"><h3>'+title+'</h3><div class="toolbar"><input id="filterRows" placeholder="بحث...">'+(canWrite()?'<button class="btn" id="addRecordBtn">إنشاء مستند</button>':'')+'</div></div><div class="table-wrap"><table><thead><tr><th>الرقم</th><th>التاريخ</th><th>'+ (adj?"المستودع":"من مستودع")+'</th><th>'+(adj?"السبب":"إلى مستودع")+'</th><th>الحالة</th><th>الإجراء</th></tr></thead><tbody>';
 rows.forEach(r=>{h+='<tr><td>'+fmt(adj?r.adjustment_number:r.transfer_number)+'</td><td>'+dt(adj?r.adjustment_date:r.transfer_date)+'</td><td>'+fmt(adj?r.warehouse_id:r.source_warehouse_id)+'</td><td>'+fmt(adj?r.reason:r.destination_warehouse_id)+'</td><td>'+status(r.status)+'</td><td>'+(r.status==="draft"&&canWrite()?'<button class="btn small" data-post-stock="'+r.id+'">ترحيل</button>':"—")+'</td></tr>';});
 h+='</tbody></table></div></section>';$("pageContent").innerHTML=h;if(canWrite())$("addRecordBtn").onclick=()=>adj?openInventoryAdjustmentForm():openInventoryTransferForm();
 $("filterRows").oninput=function(){const q=this.value.toLowerCase();Array.from(document.querySelectorAll("#pageContent tbody tr")).forEach(tr=>tr.style.display=tr.textContent.toLowerCase().includes(q)?"":"none");};
 document.querySelectorAll("[data-post-stock]").forEach(b=>b.onclick=async()=>{b.disabled=true;try{const rpc=adj?"oday_post_inventory_adjustment":"oday_post_inventory_transfer",arg=adj?{p_adjustment_id:b.dataset.postStock}:{p_transfer_id:b.dataset.postStock};const r=await db.rpc(rpc,arg);if(r.error)throw r.error;notice("تم ترحيل المستند وتحديث المخزون والقيد المحاسبي.","success");await loadModule();}catch(e){notice(e.message||"تعذر الترحيل","error");b.disabled=false;}});
}
async function openInventoryAdjustmentForm(){if(!canWrite()){notice("ليس لديك صلاحية تنفيذ هذا الإجراء في المؤسسة.","error");return;}
 const pair=await Promise.all([db.from("warehouses").select("id,name").eq("organization_id",currentOrg.id).in("branch_id",branches.map(b=>b.id)).eq("is_active",true),db.from("products").select("id,name,product_type").eq("organization_id",currentOrg.id).eq("activity_type_id",selectedActivityId).eq("is_active",true).in("product_type",["stock","manufactured"])]);
 pair.forEach(x=>{if(x.error)throw x.error;});const warehouses=pair[0].data||[],products=pair[1].data||[];if(!warehouses.length||!products.length)throw new Error("يلزم وجود مستودع وأصناف مخزنية نشطة.");
 const wh='<option value="">اختر المستودع</option>'+warehouses.map(x=>'<option value="'+x.id+'">'+esc(x.name)+'</option>').join(""),po='<option value="">اختر الصنف</option>'+products.map(x=>'<option value="'+x.id+'">'+esc(x.name)+'</option>').join("");
 $("modalTitle").textContent="تسوية مخزون";
 $("modalFields").innerHTML='<div class="form-grid"><div class="field"><label>التاريخ</label><input id="adjDate" type="date" value="'+new Date().toISOString().slice(0,10)+'"></div><div class="field"><label>الفرع</label><select id="adjBranch" required><option value="">اختر الفرع</option>'+branches.map((b,i)=>'<option value="'+b.id+'" '+(i===0?'selected':'')+'>'+esc(b.name)+'</option>').join("")+'</select></div><div class="field"><label>المستودع</label><select id="adjWarehouse">'+wh+'</select></div><div class="field"><label>سبب التسوية</label><input id="adjReason" required></div></div><div class="panel"><div class="panel-head"><h3>بنود التسوية</h3><button class="btn secondary small" id="addAdjLine" type="button">إضافة بند</button></div><div id="adjLines"></div></div>';
 $("modalNotice").className="notice";$("modal").classList.remove("hidden");
 function addLine(){const d=document.createElement("div");d.className="form-grid";d.style.cssText="padding:10px 0;border-bottom:1px solid var(--border)";d.innerHTML='<div class="field"><label>الصنف</label><select class="adjProduct">'+po+'</select></div><div class="field"><label>الحركة</label><select class="adjDirection"><option value="increase">زيادة</option><option value="decrease">نقص</option></select></div><div class="field"><label>الكمية</label><input class="adjQty" type="number" min="0.000001" step="0.000001" value="1"></div><div class="field"><label>تكلفة الوحدة (للزيادة فقط)</label><input class="adjCost" type="number" min="0" step="0.000001" value="0"></div><div class="field"><button class="btn danger small removeLine" type="button">حذف</button></div>';d.querySelector(".adjDirection").onchange=()=>{d.querySelector(".adjCost").disabled=d.querySelector(".adjDirection").value==="decrease";};d.querySelector(".removeLine").onclick=()=>d.remove();$("adjLines").appendChild(d);}
 $("addAdjLine").onclick=addLine;addLine();
 $("modalForm").onsubmit=async e=>{e.preventDefault();$("modalSubmit").disabled=true;try{const lines=Array.from(document.querySelectorAll("#adjLines .form-grid")).map((d,i)=>({organization_id:currentOrg.id,line_number:i+1,product_id:d.querySelector(".adjProduct").value,direction:d.querySelector(".adjDirection").value,quantity:Number(d.querySelector(".adjQty").value),unit_cost:Number(d.querySelector(".adjCost").value||0)}));if(!lines.length||lines.some(x=>!x.product_id||x.quantity<=0||(x.direction==="increase"&&x.unit_cost<=0)))throw new Error("راجع الأصناف والكميات وتكلفة الزيادة.");const h=await db.from("inventory_adjustments").insert({organization_id:currentOrg.id,branch_id:$("adjBranch").value||null,adjustment_date:$("adjDate").value,warehouse_id:$("adjWarehouse").value,reason:$("adjReason").value.trim(),status:"draft"}).select("id").single();if(h.error)throw h.error;const l=await db.from("inventory_adjustment_lines").insert(lines.map(x=>Object.assign({},x,{adjustment_id:h.data.id})));if(l.error)throw l.error;$("modal").classList.add("hidden");notice("تم حفظ تسوية المخزون كمسودة.","success");await loadModule();}catch(err){$("modalNotice").textContent=err.message;$("modalNotice").className="notice show error";}finally{$("modalSubmit").disabled=false;}};
}
async function openInventoryTransferForm(){if(!canWrite()){notice("ليس لديك صلاحية تنفيذ هذا الإجراء في المؤسسة.","error");return;}
 const pair=await Promise.all([db.from("warehouses").select("id,name").eq("organization_id",currentOrg.id).in("branch_id",branches.map(b=>b.id)).eq("is_active",true),db.from("products").select("id,name,product_type").eq("organization_id",currentOrg.id).eq("activity_type_id",selectedActivityId).eq("is_active",true).in("product_type",["stock","manufactured"])]);
 pair.forEach(x=>{if(x.error)throw x.error;});const warehouses=pair[0].data||[],products=pair[1].data||[];if(warehouses.length<2||!products.length)throw new Error("يلزم وجود مستودعين وصنف مخزني نشط على الأقل.");
 const wh='<option value="">اختر المستودع</option>'+warehouses.map(x=>'<option value="'+x.id+'">'+esc(x.name)+'</option>').join(""),po='<option value="">اختر الصنف</option>'+products.map(x=>'<option value="'+x.id+'">'+esc(x.name)+'</option>').join("");
 $("modalTitle").textContent="تحويل مخزون";
 $("modalFields").innerHTML='<div class="form-grid"><div class="field"><label>التاريخ</label><input id="trfDate" type="date" value="'+new Date().toISOString().slice(0,10)+'"></div><div class="field"><label>الفرع</label><select id="trfBranch" required><option value="">اختر الفرع</option>'+branches.map((b,i)=>'<option value="'+b.id+'" '+(i===0?'selected':'')+'>'+esc(b.name)+'</option>').join("")+'</select></div><div class="field"><label>من مستودع</label><select id="trfSource">'+wh+'</select></div><div class="field"><label>إلى مستودع</label><select id="trfDestination">'+wh+'</select></div><div class="field" style="grid-column:1/-1"><label>البيان</label><input id="trfDescription" required></div></div><div class="panel"><div class="panel-head"><h3>الأصناف المحولة</h3><button class="btn secondary small" id="addTrfLine" type="button">إضافة بند</button></div><div id="trfLines"></div></div>';
 $("modalNotice").className="notice";$("modal").classList.remove("hidden");
 function addLine(){const d=document.createElement("div");d.className="form-grid";d.style.cssText="padding:10px 0;border-bottom:1px solid var(--border)";d.innerHTML='<div class="field"><label>الصنف</label><select class="trfProduct">'+po+'</select></div><div class="field"><label>الكمية</label><input class="trfQty" type="number" min="0.000001" step="0.000001" value="1"></div><div class="field"><button class="btn danger small removeLine" type="button">حذف</button></div>';$("trfLines").appendChild(d);d.querySelector(".removeLine").onclick=()=>d.remove();}
 $("addTrfLine").onclick=addLine;addLine();
 $("modalForm").onsubmit=async e=>{e.preventDefault();$("modalSubmit").disabled=true;try{const lines=Array.from(document.querySelectorAll("#trfLines .form-grid")).map((d,i)=>({organization_id:currentOrg.id,line_number:i+1,product_id:d.querySelector(".trfProduct").value,quantity:Number(d.querySelector(".trfQty").value),unit_cost:0}));if(!lines.length||lines.some(x=>!x.product_id||x.quantity<=0))throw new Error("أدخل الأصناف والكميات بشكل صحيح.");const source=$("trfSource").value,dest=$("trfDestination").value;if(!source||!dest||source===dest)throw new Error("اختر مستودعين مختلفين.");const h=await db.from("inventory_transfers").insert({organization_id:currentOrg.id,branch_id:$("trfBranch").value||null,transfer_date:$("trfDate").value,source_warehouse_id:source,destination_warehouse_id:dest,description:$("trfDescription").value.trim(),status:"draft"}).select("id").single();if(h.error)throw h.error;const l=await db.from("inventory_transfer_lines").insert(lines.map(x=>Object.assign({},x,{transfer_id:h.data.id})));if(l.error)throw l.error;$("modal").classList.add("hidden");notice("تم حفظ تحويل المخزون كمسودة.","success");await loadModule();}catch(err){$("modalNotice").textContent=err.message;$("modalNotice").className="notice show error";}finally{$("modalSubmit").disabled=false;}};
}


async function renderProductionPage(rows){
 let h='<section class="panel"><div class="panel-head"><h3>أوامر الإنتاج</h3><div class="toolbar"><input id="filterRows" placeholder="بحث...">'+(canWrite()?'<button class="btn" id="addRecordBtn">أمر إنتاج جديد</button>':'')+'</div></div><div class="table-wrap"><table><thead><tr><th>رقم الأمر</th><th>التاريخ</th><th>المنتج التام</th><th>الكمية</th><th>التكلفة</th><th>الحالة</th><th>الإجراء</th></tr></thead><tbody>';
 rows.forEach(r=>{h+='<tr><td>'+fmt(r.order_number)+'</td><td>'+dt(r.order_date)+'</td><td>'+esc(r.finished_product_id)+'</td><td>'+fmt(r.output_quantity)+'</td><td>'+fmt(r.total_cost)+'</td><td>'+status(r.status)+'</td><td>'+(r.status==="draft"&&canWrite()?'<button class="btn small" data-post-production="'+r.id+'">ترحيل</button>':"—")+'</td></tr>';});
 h+='</tbody></table></div></section>';$("pageContent").innerHTML=h;if(canWrite())$("addRecordBtn").onclick=()=>openProductionForm();
 $("filterRows").oninput=function(){const q=this.value.toLowerCase();Array.from(document.querySelectorAll("#pageContent tbody tr")).forEach(tr=>tr.style.display=tr.textContent.toLowerCase().includes(q)?"":"none");};
 document.querySelectorAll("[data-post-production]").forEach(b=>b.onclick=async()=>{b.disabled=true;try{const r=await db.rpc("oday_post_production_order",{p_order_id:b.dataset.postProduction});if(r.error)throw r.error;notice("تم ترحيل أمر الإنتاج واحتساب تكلفة المنتج التام.","success");await loadModule();}catch(e){notice(e.message||"تعذر ترحيل أمر الإنتاج","error");b.disabled=false;}});
}
async function openBomForm(){if(!canWrite()){notice("ليس لديك صلاحية تنفيذ هذا الإجراء في المؤسسة.","error");return;}
 const pair=await Promise.all([db.from("products").select("id,name").eq("organization_id",currentOrg.id).eq("activity_type_id",selectedActivityId).eq("product_type","manufactured").eq("is_active",true),db.from("products").select("id,name").eq("organization_id",currentOrg.id).eq("activity_type_id",selectedActivityId).in("product_type",["stock","manufactured"]).eq("is_active",true),db.from("warehouses").select("id,name").eq("organization_id",currentOrg.id).in("branch_id",branches.map(b=>b.id)).eq("is_active",true)]);
 pair.forEach(x=>{if(x.error)throw x.error;});const finished=pair[0].data||[],materials=pair[1].data||[],warehouses=pair[2].data||[];if(!finished.length||!materials.length||!warehouses.length)throw new Error("أضف منتجاً مصنعاً ومواد ومستودعاً أولاً.");
 const fo='<option value="">اختر المنتج التام</option>'+finished.map(x=>'<option value="'+x.id+'">'+esc(x.name)+'</option>').join(""),mo='<option value="">اختر المادة</option>'+materials.map(x=>'<option value="'+x.id+'">'+esc(x.name)+'</option>').join(""),wo='<option value="">اختر المستودع</option>'+warehouses.map(x=>'<option value="'+x.id+'">'+esc(x.name)+'</option>').join("");
 $("modalTitle").textContent="إنشاء قائمة مواد";
 $("modalFields").innerHTML='<div class="form-grid"><div class="field"><label>المنتج المصنع</label><select id="bomFinished">'+fo+'</select></div><div class="field"><label>اسم القائمة</label><input id="bomName" required></div><div class="field"><label>الإصدار</label><input id="bomVersion"></div><div class="field"><label>ملاحظات</label><input id="bomNotes"></div></div><div class="panel"><div class="panel-head"><h3>المواد لكل وحدة منتج</h3><button class="btn secondary small" id="addBomLine" type="button">إضافة مادة</button></div><div id="bomLines"></div></div>';
 $("modalNotice").className="notice";$("modal").classList.remove("hidden");
 function addLine(){const d=document.createElement("div");d.className="form-grid";d.style.cssText="padding:10px 0;border-bottom:1px solid var(--border)";d.innerHTML='<div class="field"><label>المادة</label><select class="bomMaterial">'+mo+'</select></div><div class="field"><label>المستودع</label><select class="bomWarehouse">'+wo+'</select></div><div class="field"><label>الكمية لكل وحدة</label><input class="bomQty" type="number" min="0.000001" step="0.000001" value="1"></div><div class="field"><button class="btn danger small removeLine" type="button">حذف</button></div>';$("bomLines").appendChild(d);d.querySelector(".removeLine").onclick=()=>d.remove();}
 $("addBomLine").onclick=addLine;addLine();
 $("modalForm").onsubmit=async e=>{e.preventDefault();$("modalSubmit").disabled=true;try{const lines=Array.from(document.querySelectorAll("#bomLines .form-grid")).map((d,i)=>({organization_id:currentOrg.id,line_number:i+1,material_product_id:d.querySelector(".bomMaterial").value,warehouse_id:d.querySelector(".bomWarehouse").value,quantity_per_unit:Number(d.querySelector(".bomQty").value)}));if(!lines.length||lines.some(x=>!x.material_product_id||!x.warehouse_id||x.quantity_per_unit<=0))throw new Error("أكمل بيانات جميع المواد.");const h=await db.from("product_boms").insert({organization_id:currentOrg.id,finished_product_id:$("bomFinished").value,name:$("bomName").value.trim(),version:$("bomVersion").value||null,notes:$("bomNotes").value||null,is_active:true}).select("id").single();if(h.error)throw h.error;const l=await db.from("product_bom_lines").insert(lines.map(x=>Object.assign({},x,{bom_id:h.data.id})));if(l.error)throw l.error;$("modal").classList.add("hidden");notice("تم حفظ قائمة المواد.","success");await loadModule();}catch(err){$("modalNotice").textContent=err.message;$("modalNotice").className="notice show error";}finally{$("modalSubmit").disabled=false;}};
}
async function openProductionForm(){if(!canWrite()){notice("ليس لديك صلاحية تنفيذ هذا الإجراء في المؤسسة.","error");return;}
 const pair=await Promise.all([db.from("products").select("id,name").eq("organization_id",currentOrg.id).eq("activity_type_id",selectedActivityId).eq("product_type","manufactured").eq("is_active",true),db.from("products").select("id,name,product_type").eq("organization_id",currentOrg.id).eq("activity_type_id",selectedActivityId).in("product_type",["stock","manufactured"]).eq("is_active",true),db.from("warehouses").select("id,name").eq("organization_id",currentOrg.id).in("branch_id",branches.map(b=>b.id)).eq("is_active",true),db.from("product_boms").select("id,name,finished_product_id").eq("organization_id",currentOrg.id).eq("is_active",true),db.from("chart_of_accounts").select("id,account_code,name_ar").eq("organization_id",currentOrg.id).eq("activity_type_id",selectedActivityId).eq("account_type","expense").eq("is_active",true).eq("is_group",false)]);
 pair.forEach(x=>{if(x.error)throw x.error;});const finished=pair[0].data||[],materials=pair[1].data||[],warehouses=pair[2].data||[],boms=pair[3].data||[],expenses=pair[4].data||[];if(!finished.length||!materials.length||!warehouses.length)throw new Error("يلزم إضافة منتج مصنع ومواد ومستودعات.");
 const fo='<option value="">اختر المنتج التام</option>'+finished.map(x=>'<option value="'+x.id+'">'+esc(x.name)+'</option>').join(""),mo='<option value="">اختر المادة</option>'+materials.map(x=>'<option value="'+x.id+'">'+esc(x.name)+'</option>').join(""),wo='<option value="">اختر المستودع</option>'+warehouses.map(x=>'<option value="'+x.id+'">'+esc(x.name)+'</option>').join(""),bo='<option value="">إدخال المواد يدوياً</option>'+boms.map(x=>'<option value="'+x.id+'" data-product="'+x.finished_product_id+'">'+esc(x.name)+'</option>').join(""),eo='<option value="">بدون تكاليف إضافية</option>'+expenses.map(x=>'<option value="'+x.id+'">'+esc(x.account_code+" — "+x.name_ar)+'</option>').join("");
 $("modalTitle").textContent="إنشاء أمر إنتاج";
 $("modalFields").innerHTML='<div class="form-grid"><div class="field"><label>تاريخ الإنتاج</label><input id="prodDate" type="date" value="'+new Date().toISOString().slice(0,10)+'"></div><div class="field"><label>الفرع</label><select id="prodBranch" required><option value="">اختر الفرع</option>'+branches.map((b,i)=>'<option value="'+b.id+'" '+(i===0?'selected':'')+'>'+esc(b.name)+'</option>').join("")+'</select></div><div class="field"><label>المنتج التام</label><select id="prodFinished">'+fo+'</select></div><div class="field"><label>مستودع المنتج التام</label><select id="prodWarehouse">'+wo+'</select></div><div class="field"><label>كمية الإنتاج</label><input id="prodQty" type="number" min="0.000001" step="0.000001" value="1"></div><div class="field"><label>قائمة المواد</label><select id="prodBom">'+bo+'</select></div><div class="field"><label>تكاليف صناعية إضافية</label><input id="prodOverhead" type="number" min="0" step="0.000001" value="0"></div><div class="field"><label>حساب التكاليف الإضافية</label><select id="prodOverheadAccount">'+eo+'</select></div><div class="field" style="grid-column:1/-1"><label>ملاحظات</label><textarea id="prodNotes"></textarea></div></div><div class="panel"><div class="panel-head"><h3>المواد المستهلكة</h3><button class="btn secondary small" id="addProdLine" type="button">إضافة مادة</button></div><div id="prodLines"></div></div>';
 $("modalNotice").className="notice";$("modal").classList.remove("hidden");
 function addLine(){const d=document.createElement("div");d.className="form-grid";d.style.cssText="padding:10px 0;border-bottom:1px solid var(--border)";d.innerHTML='<div class="field"><label>المادة</label><select class="prodMaterial">'+mo+'</select></div><div class="field"><label>المستودع</label><select class="prodMaterialWarehouse">'+wo+'</select></div><div class="field"><label>الكمية المستهلكة</label><input class="prodMaterialQty" type="number" min="0.000001" step="0.000001" value="1"></div><div class="field"><button class="btn danger small removeLine" type="button">حذف</button></div>';$("prodLines").appendChild(d);d.querySelector(".removeLine").onclick=()=>d.remove();}
 $("addProdLine").onclick=addLine;
 $("prodBom").onchange=async()=>{const bom=$("prodBom").selectedOptions[0];if(!bom.value)return;if($("prodFinished").value!==bom.dataset.product){$("modalNotice").textContent="قائمة المواد تخص منتجاً مصنعاً آخر."; $("modalNotice").className="notice show error";$("prodBom").value="";return;}$("prodLines").innerHTML='<div class="empty">سيتم نسخ المواد من القائمة عند حفظ أمر الإنتاج.</div>';};
 $("prodFinished").onchange=()=>{const bom=$("prodBom").selectedOptions[0];if(bom&&bom.value&&bom.dataset.product!==$("prodFinished").value){$("prodBom").value="";$("prodLines").innerHTML="";}};
 $("modalForm").onsubmit=async e=>{e.preventDefault();$("modalSubmit").disabled=true;try{const output=Number($("prodQty").value),overhead=Number($("prodOverhead").value||0),bomId=$("prodBom").value;if(output<=0)throw new Error("أدخل كمية إنتاج صحيحة.");if(overhead>0&&!$("prodOverheadAccount").value)throw new Error("حدد حساب التكاليف الصناعية الإضافية.");const h=await db.from("production_orders").insert({organization_id:currentOrg.id,branch_id:$("prodBranch").value||null,order_date:$("prodDate").value,finished_product_id:$("prodFinished").value,finished_warehouse_id:$("prodWarehouse").value,output_quantity:output,overhead_amount:overhead,overhead_account_id:overhead>0?$("prodOverheadAccount").value:null,notes:$("prodNotes").value||null,status:"draft"}).select("id").single();if(h.error)throw h.error;if(bomId){const a=await db.rpc("oday_apply_bom_to_production_order",{p_production_order_id:h.data.id,p_bom_id:bomId});if(a.error)throw a.error;}else{const lines=Array.from(document.querySelectorAll("#prodLines .form-grid")).map((d,i)=>({organization_id:currentOrg.id,production_order_id:h.data.id,line_number:i+1,material_product_id:d.querySelector(".prodMaterial").value,warehouse_id:d.querySelector(".prodMaterialWarehouse").value,quantity:Number(d.querySelector(".prodMaterialQty").value),unit_cost:0}));if(!lines.length||lines.some(x=>!x.material_product_id||!x.warehouse_id||x.quantity<=0))throw new Error("أضف المواد والكميات المستهلكة أو اختر قائمة مواد.");const l=await db.from("production_order_lines").insert(lines);if(l.error)throw l.error;}$("modal").classList.add("hidden");notice("تم حفظ أمر الإنتاج كمسودة.","success");await loadModule();}catch(err){$("modalNotice").textContent=err.message;$("modalNotice").className="notice show error";}finally{$("modalSubmit").disabled=false;}};
}


async function renderPayrollPage(){
 const pair=await Promise.all([db.from("payroll_runs").select("*").eq("organization_id",currentOrg.id).in("branch_id",branches.map(b=>b.id)).order("period_start",{ascending:false}),db.from("oday_payroll_payment_status").select("*").eq("organization_id",currentOrg.id)]);
 pair.forEach(x=>{if(x.error)throw x.error;});const runs=pair[0].data||[],statuses=pair[1].data||[],map={};statuses.forEach(x=>map[x.payroll_run_id]=x);
 let h='<section class="panel"><div class="panel-head"><h3>دورات الرواتب</h3>'+(canWrite()?'<button class="btn" id="newPayrollRun">إنشاء دورة رواتب</button>':'')+'</div><div class="table-wrap"><table><thead><tr><th>من</th><th>إلى</th><th>إجمالي الأجور</th><th>الاستقطاعات</th><th>الصافي</th><th>المدفوع</th><th>المتبقي</th><th>الحالة</th><th>إجراء</th></tr></thead><tbody>';
 runs.forEach(r=>{const p=map[r.id]||{};h+='<tr><td>'+dt(r.period_start)+'</td><td>'+dt(r.period_end)+'</td><td>'+fmt(r.total_gross)+'</td><td>'+fmt(r.total_deductions)+'</td><td>'+fmt(r.total_net)+'</td><td>'+fmt(p.paid_amount||0)+'</td><td>'+fmt(p.outstanding_amount??r.total_net)+'</td><td>'+status(r.status)+'</td><td>'+(canWrite()&&r.status==="draft"?'<button class="btn small" data-rebuild-payroll="'+r.id+'">إعادة احتساب</button> <button class="btn small secondary" data-post-payroll="'+r.id+'">ترحيل</button>':(canWrite()&&Number(p.outstanding_amount||0)>0?'<button class="btn small" data-pay-payroll="'+r.id+'" data-outstanding="'+Number(p.outstanding_amount||r.total_net)+'">سداد</button>':status("paid")))+'</td></tr>';});
 h+='</tbody></table></div></section>';
 $("pageContent").innerHTML=h;if(canWrite())$("newPayrollRun").onclick=()=>openPayrollRunForm();
 document.querySelectorAll("[data-rebuild-payroll]").forEach(b=>b.onclick=async()=>{b.disabled=true;try{const r=await db.rpc("oday_rebuild_payroll_run",{p_payroll_run_id:b.dataset.rebuildPayroll});if(r.error)throw r.error;notice("تمت إعادة احتساب الرواتب.","success");await renderPayrollPage();}catch(e){notice(e.message||"تعذر احتساب الرواتب","error");b.disabled=false;}});
 document.querySelectorAll("[data-post-payroll]").forEach(b=>b.onclick=async()=>{b.disabled=true;try{const r=await db.rpc("oday_post_payroll_run",{p_payroll_run_id:b.dataset.postPayroll});if(r.error)throw r.error;notice("تم ترحيل الرواتب إلى الحسابات.","success");await renderPayrollPage();}catch(e){notice(e.message||"تعذر ترحيل الرواتب","error");b.disabled=false;}});
 document.querySelectorAll("[data-pay-payroll]").forEach(b=>b.onclick=()=>openPayrollPayment(b.dataset.payPayroll,Number(b.dataset.outstanding)));
}
async function openPayrollRunForm(){if(!canWrite()){notice("ليس لديك صلاحية تنفيذ هذا الإجراء في المؤسسة.","error");return;}
 const r=await db.from("employees").select("id,full_name,pay_basis,base_pay,branch_id").eq("organization_id",currentOrg.id).in("branch_id",branches.map(b=>b.id)).eq("is_active",true).order("full_name");if(r.error)throw r.error;const employees=r.data||[];if(!employees.length)throw new Error("أضف الموظفين أولاً قبل إنشاء دورة الرواتب.");
 $("modalTitle").textContent="إنشاء دورة رواتب";
 let h='<div class="form-grid"><div class="field"><label>من تاريخ</label><input id="payStart" type="date" required></div><div class="field"><label>إلى تاريخ</label><input id="payEnd" type="date" required></div><div class="field"><label>الفرع</label><select id="payBranch" required><option value="">اختر الفرع</option>'+branches.map((b,i)=>'<option value="'+b.id+'" '+(i===0?'selected':'')+'>'+esc(b.name)+'</option>').join("")+'</select></div></div><div class="panel"><div class="panel-head"><h3>مدخلات الموظفين</h3></div><div class="table-wrap"><table><thead><tr><th>الموظف</th><th>نظام الأجر</th><th>الأجر الأساسي</th><th>أيام العمل</th><th>ساعات العمل</th><th>إضافي</th><th>بدلات</th><th>استقطاعات</th></tr></thead><tbody>';
 employees.forEach((e,i)=>{h+='<tr data-employee="'+e.id+'" data-employee-branch="'+e.branch_id+'"><td>'+esc(e.full_name)+'</td><td>'+esc(e.pay_basis)+'</td><td>'+fmt(e.base_pay)+'</td><td><input class="payDays" type="number" min="0" step="0.01" value="0" style="width:75px" '+(e.pay_basis==="daily"?"":"disabled")+'></td><td><input class="payHours" type="number" min="0" step="0.01" value="0" style="width:75px" '+(e.pay_basis==="hourly"?"":"disabled")+'></td><td><input class="payOvertime" type="number" min="0" step="0.01" value="0" style="width:75px"></td><td><input class="payAllowance" type="number" min="0" step="0.01" value="0" style="width:75px"></td><td><input class="payDeduction" type="number" min="0" step="0.01" value="0" style="width:75px"></td></tr>';});
 h+='</tbody></table></div><p class="page-desc">للأجر اليومي أدخل الأيام، وللأجر بالساعة أدخل الساعات. الأجر الأسبوعي والشهري يُحتسب وفق مدة الدورة.</p></div>';
 $("modalFields").innerHTML=h;$("modalNotice").className="notice";$("modal").classList.remove("hidden");$("payBranch").onchange=function(){document.querySelectorAll("tr[data-employee]").forEach(tr=>{tr.style.display=tr.dataset.employeeBranch===this.value?"":"none";});};$("payBranch").dispatchEvent(new Event("change"));
 $("modalForm").onsubmit=async e=>{e.preventDefault();$("modalSubmit").disabled=true;try{const start=$("payStart").value,end=$("payEnd").value;if(!start||!end||end<start)throw new Error("حدد فترة رواتب صحيحة.");const branchId=$("payBranch").value,selectedEmployees=Array.from(document.querySelectorAll("tr[data-employee]")).filter(tr=>tr.dataset.employeeBranch===branchId);if(!branchId||!selectedEmployees.length)throw new Error("اختر فرعاً يحتوي على موظفين نشطين.");const run=await db.from("payroll_runs").insert({organization_id:currentOrg.id,branch_id:branchId,period_start:start,period_end:end,status:"draft"}).select("id").single();if(run.error)throw run.error;const inputs=selectedEmployees.map(tr=>({organization_id:currentOrg.id,payroll_run_id:run.data.id,employee_id:tr.dataset.employee,worked_days:Number(tr.querySelector(".payDays").value||0),worked_hours:Number(tr.querySelector(".payHours").value||0),overtime_amount:Number(tr.querySelector(".payOvertime").value||0),allowances:Number(tr.querySelector(".payAllowance").value||0),deductions:Number(tr.querySelector(".payDeduction").value||0)}));const ins=await db.from("payroll_work_inputs").insert(inputs);if(ins.error)throw ins.error;const rebuild=await db.rpc("oday_rebuild_payroll_run",{p_payroll_run_id:run.data.id});if(rebuild.error)throw rebuild.error;$("modal").classList.add("hidden");notice("تم إنشاء دورة الرواتب واحتساب مستحقات الموظفين.","success");await loadModule();}catch(err){$("modalNotice").textContent=err.message;$("modalNotice").className="notice show error";}finally{$("modalSubmit").disabled=false;}};
}
async function openPayrollPayment(runId,outstanding){if(!canWrite()){notice("ليس لديك صلاحية تنفيذ هذا الإجراء في المؤسسة.","error");return;}
 const runResult=await db.from("payroll_runs").select("branch_id").eq("organization_id",currentOrg.id).eq("id",runId).maybeSingle();if(runResult.error)throw runResult.error;if(!runResult.data?.branch_id)throw new Error("فرع مسير الرواتب غير محدد.");
 const r=await db.from("cash_accounts").select("id,name,branch_id").eq("organization_id",currentOrg.id).eq("branch_id",runResult.data.branch_id).eq("is_active",true);if(r.error)throw r.error;const cash=r.data||[];if(!cash.length)throw new Error("لا يوجد صندوق أو حساب بنكي نشط في فرع مسير الرواتب.");
 $("modalTitle").textContent="سداد الرواتب";
 $("modalFields").innerHTML='<div class="form-grid"><div class="field"><label>تاريخ السداد</label><input id="payDate" type="date" value="'+new Date().toISOString().slice(0,10)+'"></div><div class="field"><label>الصندوق / البنك</label><select id="payCash">'+cash.map(x=>'<option value="'+x.id+'">'+esc(x.name)+'</option>').join("")+'</select></div><div class="field"><label>المبلغ المتبقي</label><input readonly value="'+outstanding+'"></div><div class="field"><label>مبلغ السداد</label><input id="payAmount" type="number" min="0.000001" max="'+outstanding+'" step="0.000001" value="'+outstanding+'"></div><div class="field" style="grid-column:1/-1"><label>البيان</label><input id="payDesc" value="سداد رواتب"></div></div>';
 $("modalNotice").className="notice";$("modal").classList.remove("hidden");
 $("modalForm").onsubmit=async e=>{e.preventDefault();$("modalSubmit").disabled=true;try{const amount=Number($("payAmount").value);if(amount<=0||amount>outstanding)throw new Error("مبلغ السداد يتجاوز المتبقي أو غير صحيح.");const r=await db.rpc("oday_pay_payroll_run",{p_payroll_run_id:runId,p_cash_account_id:$("payCash").value,p_amount:amount,p_payment_date:$("payDate").value,p_description:$("payDesc").value||null});if(r.error)throw r.error;$("modal").classList.add("hidden");notice("تم تسجيل سداد الرواتب.","success");await loadModule();}catch(err){$("modalNotice").textContent=err.message;$("modalNotice").className="notice show error";}finally{$("modalSubmit").disabled=false;}};
}


async function renderJournalPage(){
 const r=await db.from("journal_entries").select("*").eq("organization_id",currentOrg.id).in("branch_id",branches.map(b=>b.id)).order("entry_date",{ascending:false}).limit(150);if(r.error)throw r.error;const rows=r.data||[];
 let h='<section class="panel"><div class="panel-head"><h3>القيود اليومية</h3><div class="toolbar"><input id="filterRows" placeholder="بحث في القيود...">'+(canWrite()?'<button class="btn" id="newJournal">قيد جديد</button>':'')+'</div></div><div class="table-wrap"><table><thead><tr><th>رقم القيد</th><th>التاريخ</th><th>المرجع</th><th>البيان</th><th>العملة</th><th>الحالة</th><th>الإجراء</th></tr></thead><tbody>';
 rows.forEach(x=>{h+='<tr><td>'+fmt(x.entry_number)+'</td><td>'+dt(x.entry_date)+'</td><td>'+fmt(x.reference)+'</td><td>'+fmt(x.description)+'</td><td>'+esc(x.currency_code)+'</td><td>'+status(x.status)+'</td><td>'+(canWrite()&&x.status==="draft"?'<button class="btn small" data-post-journal="'+x.id+'">ترحيل</button>':canWrite()&&x.status==="posted"&&x.source_module==="manual_journal"?'<button class="btn secondary small" data-reverse-journal="'+x.id+'">قيد عكسي</button>':"—")+'</td></tr>';});
 h+='</tbody></table></div></section>';$("pageContent").innerHTML=h;if(canWrite())$("newJournal").onclick=()=>openJournalForm();$("filterRows").oninput=function(){const q=this.value.toLowerCase();Array.from(document.querySelectorAll("#pageContent tbody tr")).forEach(tr=>tr.style.display=tr.textContent.toLowerCase().includes(q)?"":"none");};
 document.querySelectorAll("[data-post-journal]").forEach(b=>b.onclick=async()=>{b.disabled=true;try{const r=await db.rpc("oday_post_journal_entry",{p_entry_id:b.dataset.postJournal});if(r.error)throw r.error;notice("تم ترحيل القيد.","success");await loadModule();}catch(e){notice(e.message||"تعذر ترحيل القيد","error");b.disabled=false;}});
 document.querySelectorAll("[data-reverse-journal]").forEach(b=>b.onclick=()=>openJournalReversal(b.dataset.reverseJournal));
}
async function openJournalForm(){if(!canWrite()){notice("ليس لديك صلاحية تنفيذ هذا الإجراء في المؤسسة.","error");return;}
 const pair=await Promise.all([db.from("chart_of_accounts").select("id,account_code,name_ar").eq("organization_id",currentOrg.id).eq("activity_type_id",selectedActivityId).eq("is_active",true).eq("is_group",false).eq("allow_manual_entries",true).order("account_code"),db.from("parties").select("id,name").eq("organization_id",currentOrg.id).eq("activity_type_id",selectedActivityId).eq("is_active",true)]);
 pair.forEach(x=>{if(x.error)throw x.error;});const accounts=pair[0].data||[],parties=pair[1].data||[];if(accounts.length<2)throw new Error("يلزم وجود حسابين قابلين للترحيل على الأقل.");
 const ao='<option value="">اختر الحساب</option>'+accounts.map(a=>'<option value="'+a.id+'">'+esc(a.account_code+" — "+a.name_ar)+'</option>').join(""),po='<option value="">بدون طرف</option>'+parties.map(p=>'<option value="'+p.id+'">'+esc(p.name)+'</option>').join("");
 $("modalTitle").textContent="إنشاء قيد يومية";
 $("modalFields").innerHTML='<div class="form-grid"><div class="field"><label>تاريخ القيد</label><input id="jeDate" type="date" value="'+new Date().toISOString().slice(0,10)+'"></div><div class="field"><label>الفرع</label><select id="jeBranch" required><option value="">اختر الفرع</option>'+branches.map((b,i)=>'<option value="'+b.id+'" '+(i===0?'selected':'')+'>'+esc(b.name)+'</option>').join("")+'</select></div><div class="field"><label>المرجع</label><input id="jeReference"></div><div class="field"><label>البيان</label><input id="jeDescription" required></div></div><div class="panel"><div class="panel-head"><h3>سطور القيد</h3><button class="btn secondary small" id="addJeLine" type="button">إضافة سطر</button></div><div id="jeLines"></div><div id="jeTotals" class="empty"></div></div>';
 $("modalNotice").className="notice";$("modal").classList.remove("hidden");
 function addLine(){const d=document.createElement("div");d.className="form-grid";d.style.cssText="padding:10px 0;border-bottom:1px solid var(--border)";d.innerHTML='<div class="field"><label>الحساب</label><select class="jeAccount">'+ao+'</select></div><div class="field"><label>الطرف</label><select class="jeParty">'+po+'</select></div><div class="field"><label>البيان</label><input class="jeDesc"></div><div class="field"><label>مدين</label><input class="jeDebit" type="number" min="0" step="0.000001" value="0"></div><div class="field"><label>دائن</label><input class="jeCredit" type="number" min="0" step="0.000001" value="0"></div><div class="field"><button class="btn danger small removeLine" type="button">حذف</button></div>';$("jeLines").appendChild(d);d.querySelector(".removeLine").onclick=()=>{d.remove();sumLines();};d.querySelectorAll("input").forEach(x=>x.oninput=sumLines);}
 function sumLines(){let d=0,c=0;document.querySelectorAll("#jeLines .form-grid").forEach(x=>{d+=Number(x.querySelector(".jeDebit").value||0);c+=Number(x.querySelector(".jeCredit").value||0);});$("jeTotals").textContent="إجمالي المدين: "+d.toFixed(2)+" | إجمالي الدائن: "+c.toFixed(2)+" | الفرق: "+(d-c).toFixed(2);}
 $("addJeLine").onclick=addLine;addLine();addLine();
 $("modalForm").onsubmit=async e=>{e.preventDefault();$("modalSubmit").disabled=true;try{const lines=Array.from(document.querySelectorAll("#jeLines .form-grid")).map((d,i)=>({organization_id:currentOrg.id,line_number:i+1,account_id:d.querySelector(".jeAccount").value,party_id:d.querySelector(".jeParty").value||null,description:d.querySelector(".jeDesc").value||null,debit:Number(d.querySelector(".jeDebit").value||0),credit:Number(d.querySelector(".jeCredit").value||0)}));if(lines.length<2||lines.some(x=>!x.account_id||(x.debit>0&&x.credit>0)||(x.debit===0&&x.credit===0)))throw new Error("كل سطر يحتاج حساباً ومبلغاً في جانب واحد فقط.");const debit=lines.reduce((a,x)=>a+x.debit,0),credit=lines.reduce((a,x)=>a+x.credit,0);if(Math.abs(debit-credit)>0.000001)throw new Error("القيد غير متوازن؛ يجب أن يتساوى المدين والدائن.");const date=$("jeDate").value;const period=await db.from("fiscal_periods").select("id").eq("organization_id",currentOrg.id).eq("activity_type_id",selectedActivityId).eq("status","open").lte("starts_on",date).gte("ends_on",date).maybeSingle();if(period.error)throw period.error;if(!period.data)throw new Error("لا توجد فترة مالية مفتوحة لهذا التاريخ.");const header=await db.from("journal_entries").insert({organization_id:currentOrg.id,branch_id:$("jeBranch").value||null,fiscal_period_id:period.data.id,entry_date:date,reference:$("jeReference").value||null,source_module:"manual_journal",description:$("jeDescription").value.trim(),currency_code:currentOrg.currency_code,exchange_rate:1,status:"draft"}).select("id").single();if(header.error)throw header.error;const ins=await db.from("journal_lines").insert(lines.map(x=>Object.assign({},x,{journal_entry_id:header.data.id})));if(ins.error)throw ins.error;$("modal").classList.add("hidden");notice("تم حفظ القيد كمسودة. يمكنك ترحيله من القائمة.","success");await loadModule();}catch(err){$("modalNotice").textContent=err.message;$("modalNotice").className="notice show error";}finally{$("modalSubmit").disabled=false;}};
}
async function openJournalReversal(id){if(!canWrite()){notice("ليس لديك صلاحية تنفيذ هذا الإجراء في المؤسسة.","error");return;}
 $("modalTitle").textContent="إنشاء قيد عكسي";
 $("modalFields").innerHTML='<div class="field"><label>تاريخ القيد العكسي</label><input id="revDate" type="date" value="'+new Date().toISOString().slice(0,10)+'"></div><div class="field"><label>البيان</label><input id="revDesc" value="عكس قيد سابق"></div>';
 $("modalNotice").className="notice";$("modal").classList.remove("hidden");
 $("modalForm").onsubmit=async e=>{e.preventDefault();$("modalSubmit").disabled=true;try{const r=await db.rpc("oday_reverse_journal_entry",{p_entry_id:id,p_reversal_date:$("revDate").value,p_description:$("revDesc").value||null});if(r.error)throw r.error;$("modal").classList.add("hidden");notice("تم إنشاء القيد العكسي وترحيله.","success");await loadModule();}catch(err){$("modalNotice").textContent=err.message;$("modalNotice").className="notice show error";}finally{$("modalSubmit").disabled=false;}};
}


async function openAccountForm(){if(!canWrite()){notice("ليس لديك صلاحية تنفيذ هذا الإجراء في المؤسسة.","error");return;}
 const r=await db.from("chart_of_accounts").select("id,account_code,name_ar,account_type").eq("organization_id",currentOrg.id).eq("activity_type_id",selectedActivityId).eq("is_active",true).eq("is_group",true).order("account_code");if(r.error)throw r.error;const parents=r.data||[];
 $("modalTitle").textContent="إضافة حساب إلى دليل الحسابات";
 $("modalFields").innerHTML='<div class="form-grid"><div class="field"><label>رمز الحساب</label><input id="accCode" required></div><div class="field"><label>اسم الحساب</label><input id="accName" required></div><div class="field"><label>الحساب الأب</label><select id="accParent"><option value="">حساب رئيسي</option>'+parents.map(x=>'<option value="'+x.id+'">'+esc(x.account_code+" — "+x.name_ar)+'</option>').join("")+'</select></div><div class="field"><label>نوع الحساب</label><select id="accType"><option value="asset">أصول</option><option value="liability">التزامات</option><option value="equity">حقوق ملكية</option><option value="revenue">إيرادات</option><option value="expense">مصروفات</option></select></div><div class="field"><label>الطبيعة</label><select id="accNormal"><option value="debit">مدين</option><option value="credit">دائن</option></select></div><div class="field"><label><input id="accGroup" type="checkbox" style="width:auto;height:auto"> حساب تجميعي</label></div><div class="field"><label><input id="accManual" type="checkbox" checked style="width:auto;height:auto"> يسمح بالقيود اليدوية</label></div></div>';
 $("modalNotice").className="notice";$("modal").classList.remove("hidden");
 $("accGroup").onchange=()=>{if($("accGroup").checked){$("accManual").checked=false;$("accManual").disabled=true;}else $("accManual").disabled=false;};
 $("modalForm").onsubmit=async e=>{e.preventDefault();$("modalSubmit").disabled=true;try{const group=$("accGroup").checked;const payload={organization_id:currentOrg.id,activity_type_id:selectedActivityId,account_code:$("accCode").value.trim(),name_ar:$("accName").value.trim(),parent_id:$("accParent").value||null,account_type:$("accType").value,normal_balance:$("accNormal").value,is_group:group,allow_manual_entries:group?false:$("accManual").checked,is_active:true};const r=await db.from("chart_of_accounts").insert(payload);if(r.error)throw r.error;$("modal").classList.add("hidden");notice("تمت إضافة الحساب إلى الدليل.","success");await loadModule();}catch(err){$("modalNotice").textContent=err.message;$("modalNotice").className="notice show error";}finally{$("modalSubmit").disabled=false;}};
}


async function openCashAccountForm(){if(!canWrite()){notice("ليس لديك صلاحية تنفيذ هذا الإجراء في المؤسسة.","error");return;}
 const r=await db.from("chart_of_accounts").select("id,account_code,name_ar").eq("organization_id",currentOrg.id).eq("activity_type_id",selectedActivityId).eq("account_type","asset").eq("is_active",true).eq("is_group",false).order("account_code");if(r.error)throw r.error;const accounts=r.data||[];if(!accounts.length)throw new Error("لا يوجد حساب أصل قابل للربط في دليل الحسابات.");
 $("modalTitle").textContent="إضافة صندوق أو حساب بنكي";
 $("modalFields").innerHTML='<div class="form-grid"><div class="field"><label>رمز الحساب النقدي</label><input id="caCode" required></div><div class="field"><label>الاسم</label><input id="caName" required></div><div class="field"><label>النوع</label><select id="caKind"><option value="cash">صندوق نقدي</option><option value="bank">حساب بنكي</option><option value="visa">فيزا</option><option value="wallet">محفظة إلكترونية</option></select></div><div class="field"><label>الحساب في دليل الحسابات</label><select id="caAccount">'+accounts.map(a=>'<option value="'+a.id+'">'+esc(a.account_code+" — "+a.name_ar)+'</option>').join("")+'</select></div><div class="field"><label>الفرع</label><select id="caBranch" required><option value="">اختر الفرع</option>'+branches.map((b,i)=>'<option value="'+b.id+'" '+(i===0?'selected':'')+'>'+esc(b.name)+'</option>').join("")+'</select></div></div>';
 $("modalNotice").className="notice";$("modal").classList.remove("hidden");
 $("modalForm").onsubmit=async e=>{e.preventDefault();$("modalSubmit").disabled=true;try{const r=await db.from("cash_accounts").insert({organization_id:currentOrg.id,code:$("caCode").value.trim(),name:$("caName").value.trim(),account_kind:$("caKind").value,account_id:$("caAccount").value,branch_id:$("caBranch").value||null,is_active:true});if(r.error)throw r.error;$("modal").classList.add("hidden");notice("تم إضافة الحساب النقدي.","success");await loadModule();}catch(err){$("modalNotice").textContent=err.message;$("modalNotice").className="notice show error";}finally{$("modalSubmit").disabled=false;}};
}


async function openTaxCodeForm(){if(!canWrite()){notice("ليس لديك صلاحية تنفيذ هذا الإجراء في المؤسسة.","error");return;}
 const pair=await Promise.all([
  db.from("chart_of_accounts").select("id,account_code,name_ar").eq("organization_id",currentOrg.id).eq("activity_type_id",selectedActivityId).eq("account_type","liability").eq("is_active",true).eq("is_group",false).order("account_code"),
  db.from("chart_of_accounts").select("id,account_code,name_ar").eq("organization_id",currentOrg.id).eq("activity_type_id",selectedActivityId).eq("account_type","asset").like("account_code","14%").eq("is_active",true).eq("is_group",false).order("account_code")
 ]);
 pair.forEach(x=>{if(x.error)throw x.error;});const sales=pair[0].data||[],purchase=pair[1].data||[];
 $("modalTitle").textContent="إضافة رمز ضريبي";
 $("modalFields").innerHTML='<div class="form-grid"><div class="field"><label>رمز الضريبة</label><input id="taxCode" required></div><div class="field"><label>اسم الضريبة</label><input id="taxName" required></div><div class="field"><label>النسبة %</label><input id="taxRate" type="number" min="0" max="100" step="0.000001" required></div><div class="field"><label>تاريخ السريان</label><input id="taxFrom" type="date" value="'+new Date().toISOString().slice(0,10)+'"></div><div class="field"><label>تاريخ الانتهاء (اختياري)</label><input id="taxTo" type="date"></div><div class="field"><label><input id="taxRecoverable" type="checkbox" checked style="width:auto;height:auto"> ضريبة مشتريات قابلة للاسترداد</label></div><div class="field"><label>حساب ضريبة المخرجات (مبيعات)</label><select id="taxSalesAccount"><option value="">استخدم الحساب الافتراضي</option>'+sales.map(a=>'<option value="'+a.id+'">'+esc(a.account_code+" — "+a.name_ar)+'</option>').join("")+'</select></div><div class="field"><label>حساب ضريبة المدخلات (مشتريات)</label><select id="taxPurchaseAccount"><option value="">استخدم الحساب الافتراضي</option>'+purchase.map(a=>'<option value="'+a.id+'">'+esc(a.account_code+" — "+a.name_ar)+'</option>').join("")+'</select></div></div>';
 $("modalNotice").className="notice";$("modal").classList.remove("hidden");
 $("modalForm").onsubmit=async e=>{e.preventDefault();$("modalSubmit").disabled=true;try{const rate=Number($("taxRate").value);if(rate<0||rate>100)throw new Error("نسبة الضريبة يجب أن تكون بين صفر و100.");const payload={organization_id:currentOrg.id,activity_type_id:selectedActivityId,code:$("taxCode").value.trim(),name_ar:$("taxName").value.trim(),rate,is_recoverable:$("taxRecoverable").checked,is_inclusive:false,effective_from:$("taxFrom").value,effective_to:$("taxTo").value||null,sales_tax_account_id:$("taxSalesAccount").value||null,purchase_tax_account_id:$("taxRecoverable").checked?($("taxPurchaseAccount").value||null):null,is_active:true};const r=await db.from("tax_codes").insert(payload);if(r.error)throw r.error;$("modal").classList.add("hidden");notice("تم حفظ الرمز الضريبي. سيتم استخدام الحسابات المحددة عند الترحيل.","success");await loadModule();}catch(err){$("modalNotice").textContent=err.message;$("modalNotice").className="notice show error";}finally{$("modalSubmit").disabled=false;}};
}


async function openExchangeRateForm(){if(!canWrite()){notice("ليس لديك صلاحية تنفيذ هذا الإجراء في المؤسسة.","error");return;}
 $("modalTitle").textContent="إضافة سعر صرف";
 $("modalFields").innerHTML='<div class="form-grid"><div class="field"><label>رمز العملة (3 أحرف)</label><input id="fxCurrency" maxlength="3" placeholder="USD" required></div><div class="field"><label>تاريخ السعر</label><input id="fxDate" type="date" value="'+new Date().toISOString().slice(0,10)+'" required></div><div class="field"><label>سعر الصرف إلى العملة الأساسية ('+esc(currentOrg.currency_code)+')</label><input id="fxRate" type="number" min="0.0000000001" step="0.0000000001" required></div></div><p class="page-desc">أدخل عدد وحدات العملة الأساسية مقابل وحدة واحدة من العملة المحددة. لا يتم افتراض أي سعر صرف.</p>';
 $("modalNotice").className="notice";$("modal").classList.remove("hidden");
 $("modalForm").onsubmit=async e=>{e.preventDefault();$("modalSubmit").disabled=true;try{const code=$("fxCurrency").value.trim().toUpperCase(),rate=Number($("fxRate").value);if(!/^[A-Z]{3}$/.test(code))throw new Error("رمز العملة يجب أن يتكون من ثلاثة أحرف لاتينية.");if(code===currentOrg.currency_code)throw new Error("لا تضف سعر صرف للعملة الأساسية.");if(rate<=0)throw new Error("سعر الصرف يجب أن يكون أكبر من صفر.");const r=await db.from("organization_currency_rates").insert({organization_id:currentOrg.id,activity_type_id:selectedActivityId,currency_code:code,rate_date:$("fxDate").value,rate_to_base:rate});if(r.error)throw r.error;$("modal").classList.add("hidden");notice("تم حفظ سعر الصرف. سيظهر في مستندات ذلك التاريخ.","success");await loadModule();}catch(err){$("modalNotice").textContent=err.message;$("modalNotice").className="notice show error";}finally{$("modalSubmit").disabled=false;}};
}


async function renderFiscalPeriodsPage(){
 const r=await db.from("fiscal_periods").select("id,name,starts_on,ends_on,status,closed_at,reopened_at").eq("organization_id",currentOrg.id).eq("activity_type_id",selectedActivityId).order("starts_on",{ascending:false});if(r.error)throw r.error;const rows=r.data||[];
 let h='<section class="panel"><div class="panel-head"><h3>الفترات المالية</h3><p class="page-desc">لا يمكن ترحيل مستند إلى فترة مغلقة. افتح الفترة فقط عند الحاجة وبصلاحية محاسبية.</p></div><div class="table-wrap"><table><thead><tr><th>الفترة</th><th>من</th><th>إلى</th><th>الحالة</th><th>آخر إغلاق</th><th>الإجراء</th></tr></thead><tbody>';
 rows.forEach(x=>{h+='<tr><td>'+esc(x.name)+'</td><td>'+dt(x.starts_on)+'</td><td>'+dt(x.ends_on)+'</td><td>'+status(x.status)+'</td><td>'+dt(x.closed_at)+'</td><td>'+(canAdministerOrg()?(x.status==="open"?'<button class="btn small danger" data-period="'+x.id+'" data-next="closed">إغلاق الفترة</button>':'<button class="btn small secondary" data-period="'+x.id+'" data-next="open">إعادة فتح</button>'):"—")+'</td></tr>';});
 h+='</tbody></table></div></section>';$("pageContent").innerHTML=h;
 document.querySelectorAll("[data-period]").forEach(b=>b.onclick=async()=>{const next=b.dataset.next;if(next==="closed"&&!confirm("تأكيد إغلاق الفترة؟ لن يمكن ترحيل مستندات جديدة داخلها."))return;b.disabled=true;try{const r=await db.rpc("oday_set_fiscal_period_status",{p_period_id:b.dataset.period,p_status:next});if(r.error)throw r.error;notice(next==="closed"?"تم إغلاق الفترة المالية.":"تمت إعادة فتح الفترة المالية.","success");await loadModule();}catch(e){notice(e.message||"تعذر تغيير حالة الفترة","error");b.disabled=false;}});
}


async function renderOpeningBalancesPage(){
 const r=await db.from("opening_balance_batches").select("*").eq("organization_id",currentOrg.id).in("branch_id",branches.map(b=>b.id)).order("effective_date",{ascending:false});if(r.error)throw r.error;const rows=r.data||[];
 let h='<section class="panel"><div class="panel-head"><h3>الأرصدة الافتتاحية</h3>'+(canWrite()?'<button class="btn" id="newOpeningBatch">دفعة أرصدة افتتاحية</button>':'')+'</div><div class="table-wrap"><table><thead><tr><th>رقم الدفعة</th><th>تاريخ الأرصدة</th><th>البيان</th><th>مدين</th><th>دائن</th><th>الحالة</th><th>الإجراء</th></tr></thead><tbody>';
 rows.forEach(x=>{h+='<tr><td>'+fmt(x.batch_number)+'</td><td>'+dt(x.effective_date)+'</td><td>'+fmt(x.description)+'</td><td>'+fmt(x.total_debit)+'</td><td>'+fmt(x.total_credit)+'</td><td>'+status(x.status)+'</td><td>'+(canWrite()&&x.status==="draft"?'<button class="btn small" data-post-opening="'+x.id+'">ترحيل</button>':"—")+'</td></tr>';});
 h+='</tbody></table></div></section>';$("pageContent").innerHTML=h;if(canWrite())$("newOpeningBatch").onclick=()=>openOpeningBalanceForm();
 document.querySelectorAll("[data-post-opening]").forEach(b=>b.onclick=async()=>{b.disabled=true;try{const r=await db.rpc("oday_post_opening_balance",{p_batch_id:b.dataset.postOpening});if(r.error)throw r.error;notice("تم ترحيل الأرصدة الافتتاحية وربطها بالقيد والمخزون.","success");await loadModule();}catch(e){notice(e.message||"تعذر ترحيل الأرصدة","error");b.disabled=false;}});
}
async function openOpeningBalanceForm(){if(!canWrite()){notice("ليس لديك صلاحية تنفيذ هذا الإجراء في المؤسسة.","error");return;}
 const pair=await Promise.all([
  db.from("chart_of_accounts").select("id,account_code,name_ar,account_type").eq("organization_id",currentOrg.id).eq("activity_type_id",selectedActivityId).eq("is_active",true).eq("is_group",false).order("account_code"),
  db.from("parties").select("id,name,party_type,receivable_account_id,payable_account_id").eq("organization_id",currentOrg.id).eq("activity_type_id",selectedActivityId).eq("is_active",true),
  db.from("cash_accounts").select("id,name,account_id,branch_id").eq("organization_id",currentOrg.id).in("branch_id",branches.map(b=>b.id)).eq("is_active",true),
  db.from("products").select("id,name,product_type,inventory_account_id").eq("organization_id",currentOrg.id).eq("activity_type_id",selectedActivityId).eq("is_active",true).in("product_type",["stock","manufactured"]),
  db.from("warehouses").select("id,name,branch_id").eq("organization_id",currentOrg.id).in("branch_id",branches.map(b=>b.id)).eq("is_active",true)
 ]);
 pair.forEach(x=>{if(x.error)throw x.error;});const accounts=pair[0].data||[],parties=pair[1].data||[],cash=pair[2].data||[],products=pair[3].data||[],warehouses=pair[4].data||[];
 const controlIds=new Set(parties.flatMap(p=>[p.receivable_account_id,p.payable_account_id].filter(Boolean)));const generalAccounts=accounts.filter(x=>!controlIds.has(x.id)&&!["1200","2110"].includes(x.account_code));const ao='<option value="">اختر الحساب</option>'+generalAccounts.map(x=>'<option value="'+x.id+'">'+esc(x.account_code+" — "+x.name_ar)+'</option>').join(""),po='<option value="">اختر الطرف</option>'+parties.map(x=>'<option value="'+x.id+'">'+esc(x.name)+'</option>').join(""),co='<option value="">اختر الصندوق</option>'+cash.map(x=>'<option value="'+x.id+'">'+esc(x.name)+'</option>').join(""),pro='<option value="">اختر الصنف</option>'+products.map(x=>'<option value="'+x.id+'">'+esc(x.name)+'</option>').join(""),wo='<option value="">اختر المستودع</option>'+warehouses.map(x=>'<option value="'+x.id+'">'+esc(x.name)+'</option>').join("");
 $("modalTitle").textContent="إدخال الأرصدة الافتتاحية";
 $("modalFields").innerHTML='<div class="form-grid"><div class="field"><label>تاريخ الأرصدة</label><input id="obDate" type="date" value="'+new Date().toISOString().slice(0,10)+'"></div><div class="field"><label>الفرع</label><select id="obBranch" required><option value="">اختر الفرع</option>'+branches.map((b,i)=>'<option value="'+b.id+'" '+(i===0?'selected':'')+'>'+esc(b.name)+'</option>').join("")+'</select></div><div class="field" style="grid-column:1/-1"><label>البيان</label><input id="obDescription" required></div></div><div class="panel"><div class="panel-head"><h3>تفاصيل الأرصدة</h3><button class="btn secondary small" type="button" id="addObLine">إضافة سطر</button></div><div id="obLines"></div><div id="obTotals" class="empty"></div></div>';
 $("modalNotice").className="notice";$("modal").classList.remove("hidden");
 function addLine(){
  const d=document.createElement("div");d.className="form-grid ob-line";d.style.cssText="padding:12px 0;border-bottom:1px solid var(--border)";
  d.innerHTML='<div class="field"><label>نوع الرصيد</label><select class="obType"><option value="account">حساب عام</option><option value="receivable">ذمم عميل</option><option value="payable">ذمم مورد</option><option value="cash">صندوق / بنك</option><option value="inventory">مخزون افتتاحي</option></select></div>'+
   '<div class="field obAccountWrap"><label>الحساب</label><select class="obAccount">'+ao+'</select></div>'+
   '<div class="field obPartyWrap"><label>العميل / المورد</label><select class="obParty">'+po+'</select></div>'+
   '<div class="field obCashWrap"><label>الصندوق / البنك</label><select class="obCash">'+co+'</select></div>'+
   '<div class="field obProductWrap"><label>الصنف</label><select class="obProduct">'+pro+'</select></div>'+
   '<div class="field obWarehouseWrap"><label>المستودع</label><select class="obWarehouse">'+wo+'</select></div>'+
   '<div class="field obDebitWrap"><label>مدين</label><input class="obDebit" type="number" min="0" step="0.000001" value="0"></div>'+
   '<div class="field obCreditWrap"><label>دائن</label><input class="obCredit" type="number" min="0" step="0.000001" value="0"></div>'+
   '<div class="field obQtyWrap"><label>الكمية</label><input class="obQty" type="number" min="0" step="0.000001" value="0"></div>'+
   '<div class="field obCostWrap"><label>تكلفة الوحدة</label><input class="obCost" type="number" min="0" step="0.000001" value="0"></div>'+
   '<div class="field"><label>البيان</label><input class="obLineDesc"></div><div class="field"><button class="btn danger small obRemove" type="button">حذف</button></div>';
  $("obLines").appendChild(d);
  refreshOpeningCashLines();refreshOpeningWarehouseLines();
  const type=d.querySelector(".obType");
  function sync(){
   const t=type.value;
   d.querySelector(".obAccountWrap").style.display=t==="account"?"":"none";
   d.querySelector(".obPartyWrap").style.display=["receivable","payable"].includes(t)?"":"none";
   d.querySelector(".obCashWrap").style.display=t==="cash"?"":"none";
   d.querySelector(".obProductWrap").style.display=t==="inventory"?"":"none";
   d.querySelector(".obWarehouseWrap").style.display=t==="inventory"?"":"none";
   d.querySelector(".obQtyWrap").style.display=t==="inventory"?"":"none";
   d.querySelector(".obCostWrap").style.display=t==="inventory"?"":"none";
   d.querySelector(".obDebitWrap").style.display=["payable","inventory"].includes(t)?"none":"";
   d.querySelector(".obCreditWrap").style.display=["receivable","cash","inventory"].includes(t)?"none":"";
   if(t==="receivable"||t==="cash"||t==="inventory")d.querySelector(".obCredit").value=0;
   if(t==="payable")d.querySelector(".obDebit").value=0;
   calc();
  }
  type.onchange=sync;d.querySelector(".obRemove").onclick=()=>{d.remove();calc();};d.querySelectorAll("input,select").forEach(x=>x.addEventListener("input",calc));sync();
 }
 function calc(){let debit=0,credit=0;document.querySelectorAll(".ob-line").forEach(d=>{const t=d.querySelector(".obType").value;if(t==="inventory"){debit+=Number(d.querySelector(".obQty").value||0)*Number(d.querySelector(".obCost").value||0);}else{debit+=Number(d.querySelector(".obDebit").value||0);credit+=Number(d.querySelector(".obCredit").value||0);}});$("obTotals").textContent="إجمالي المدين: "+debit.toFixed(2)+" | إجمالي الدائن: "+credit.toFixed(2)+" | الفرق: "+(debit-credit).toFixed(2);}
 $("addObLine").onclick=addLine;addLine();
 $("modalForm").onsubmit=async e=>{
  e.preventDefault();$("modalSubmit").disabled=true;
  try{
   const lines=[];let debit=0,credit=0;
   for(const [i,d] of Array.from(document.querySelectorAll(".ob-line")).entries()){
    const type=d.querySelector(".obType").value,partyId=d.querySelector(".obParty").value,cashId=d.querySelector(".obCash").value,productId=d.querySelector(".obProduct").value,warehouseId=d.querySelector(".obWarehouse").value,qty=Number(d.querySelector(".obQty").value||0),cost=Number(d.querySelector(".obCost").value||0);
    let accountId=d.querySelector(".obAccount").value,dr=Number(d.querySelector(".obDebit").value||0),cr=Number(d.querySelector(".obCredit").value||0),line={organization_id:currentOrg.id,line_number:i+1,line_type:type,party_id:null,cash_account_id:null,product_id:null,warehouse_id:null,quantity:0,unit_cost:0,debit:dr,credit:cr,description:d.querySelector(".obLineDesc").value||null};
    if(type==="receivable"||type==="payable"){const p=parties.find(x=>x.id===partyId);if(!p)throw new Error("حدد العميل أو المورد.");accountId=type==="receivable"?p.receivable_account_id:p.payable_account_id;line.party_id=partyId;dr=type==="receivable"?Number(d.querySelector(".obDebit").value||0):0;cr=type==="payable"?Number(d.querySelector(".obCredit").value||0):0;line.debit=dr;line.credit=cr;}
    if(type==="cash"){const c=cash.find(x=>x.id===cashId);if(!c)throw new Error("حدد الصندوق أو البنك.");accountId=c.account_id;line.cash_account_id=cashId;line.debit=Number(d.querySelector(".obDebit").value||0);line.credit=Number(d.querySelector(".obCredit").value||0);}
    if(type==="inventory"){const p=products.find(x=>x.id===productId);if(!p||!warehouseId||qty<=0||cost<=0)throw new Error("حدد الصنف والمستودع والكمية وتكلفة الوحدة للمخزون.");accountId=p.inventory_account_id;line.product_id=productId;line.warehouse_id=warehouseId;line.quantity=qty;line.unit_cost=cost;line.debit=Number((qty*cost).toFixed(6));line.credit=0;}
    if(!accountId)throw new Error("الحساب المرتبط بالسطر غير محدد.");
    if(type==="account"&&((dr>0&&cr>0)||(dr===0&&cr===0)))throw new Error("سطر الحساب العام يحتاج مبلغاً في جانب واحد فقط.");
    if(type==="receivable"&&dr<=0)throw new Error("رصيد العميل الافتتاحي يجب أن يكون مديناً.");
    if(type==="payable"&&cr<=0)throw new Error("رصيد المورد الافتتاحي يجب أن يكون دائناً.");
    if(type==="cash"&&line.debit<=0)throw new Error("رصيد الصندوق الافتتاحي يجب أن يكون مديناً.");
    line.account_id=accountId;debit+=line.debit;credit+=line.credit;lines.push(line);
   }
   if(!lines.length||Math.abs(debit-credit)>0.000001)throw new Error("الأرصدة الافتتاحية غير متوازنة. يجب أن يتساوى المدين والدائن.");
   const batch=await db.from("opening_balance_batches").insert({organization_id:currentOrg.id,branch_id:$("obBranch").value||null,effective_date:$("obDate").value,description:$("obDescription").value.trim(),status:"draft"}).select("id").single();if(batch.error)throw batch.error;
   const ins=await db.from("opening_balance_lines").insert(lines.map(x=>Object.assign({},x,{batch_id:batch.data.id})));if(ins.error)throw ins.error;const totals=await db.from("opening_balance_batches").update({total_debit:Number(debit.toFixed(6)),total_credit:Number(credit.toFixed(6))}).eq("organization_id",currentOrg.id).eq("id",batch.data.id);if(totals.error)throw totals.error;
   $("modal").classList.add("hidden");notice("تم حفظ دفعة الأرصدة الافتتاحية كمسودة.","success");await loadModule();
  }catch(err){$("modalNotice").textContent=err.message;$("modalNotice").className="notice show error";}
  finally{$("modalSubmit").disabled=false;}
 };
}


async function renderProductsPage(rows){
 let h='<section class="panel"><div class="panel-head"><h3>الأصناف والخدمات</h3><div class="toolbar"><input id="filterRows" placeholder="بحث في الأصناف...">'+(canWrite()?'<button class="btn" id="addRecordBtn">إضافة صنف</button>':'')+'</div></div><div class="table-wrap"><table><thead><tr><th>الرمز</th><th>الباركود</th><th>الصنف</th><th>النوع</th><th>الوحدة</th><th>التكلفة</th><th>سعر البيع</th><th>المخزون</th><th>نقطة البيع</th><th>الإجراء</th></tr></thead><tbody>';
 const stock=await db.from("oday_inventory_stock_summary").select("product_id,quantity_on_hand").eq("organization_id",currentOrg.id);if(stock.error)throw stock.error;const qty={};(stock.data||[]).forEach(x=>qty[x.product_id]=(qty[x.product_id]||0)+Number(x.quantity_on_hand||0));
 rows.forEach(x=>{h+='<tr><td>'+fmt(x.sku)+'</td><td>'+fmt(x.barcode)+'</td><td>'+esc(x.name)+'</td><td>'+esc(x.product_type)+'</td><td>'+esc(x.unit_name)+'</td><td>'+fmt(x.cost_price)+'</td><td>'+fmt(x.sale_price)+'</td><td>'+fmt(qty[x.id]||0)+'</td><td>'+status(x.is_visible_in_pos?"active":"closed")+'</td><td>'+(canWrite()?'<button class="btn small '+(x.is_visible_in_pos?"secondary":"")+'" data-toggle-pos="'+x.id+'" data-visible="'+x.is_visible_in_pos+'">'+(x.is_visible_in_pos?"إخفاء من POS":"إظهار في POS")+'</button>':"—")+'</td></tr>';});
 h+='</tbody></table></div></section>';$("pageContent").innerHTML=h;if(canWrite())$("addRecordBtn").onclick=()=>openCreateForm("products");
 $("filterRows").oninput=function(){const q=this.value.toLowerCase();Array.from(document.querySelectorAll("#pageContent tbody tr")).forEach(tr=>tr.style.display=tr.textContent.toLowerCase().includes(q)?"":"none");};
 if(canWrite())document.querySelectorAll("[data-toggle-pos]").forEach(b=>b.onclick=async()=>{b.disabled=true;try{const next=b.dataset.visible!=="true";const r=await db.from("products").update({is_visible_in_pos:next}).eq("organization_id",currentOrg.id).eq("id",b.dataset.togglePos);if(r.error)throw r.error;notice(next?"تم إظهار الصنف في نقطة البيع.":"تم إخفاء الصنف من نقطة البيع دون حذفه.","success");await loadModule();}catch(e){notice(e.message||"تعذر تغيير ظهور الصنف","error");b.disabled=false;}});
}

function renderReports(){
 const now=new Date(),today=now.toISOString().slice(0,10);now.setDate(1);const from=now.toISOString().slice(0,10);
 Object.assign(labels,{activity_name:"النشاط",is_consolidated_total:"نوع السطر",opening_debit:"افتتاحي مدين",opening_credit:"افتتاحي دائن",period_debit:"حركة مدين",period_credit:"حركة دائن",closing_debit:"ختامي مدين",closing_credit:"ختامي دائن",amount:"المبلغ",balance:"الرصيد"});
 let buttons='<button class="btn" data-report="trial">ميزان مراجعة النشاط الحالي</button><button class="btn secondary" data-report="income">أرباح وخسائر النشاط الحالي</button><button class="btn secondary" data-report="balance">مركز مالي النشاط الحالي</button>';
 if(canAdministerOrg())buttons+='<button class="btn" data-report="consolidated_trial">ميزان مراجعة موحد</button><button class="btn secondary" data-report="consolidated_income">أرباح وخسائر موحدة</button><button class="btn secondary" data-report="consolidated_balance">مركز مالي موحد</button>';
 $("pageContent").innerHTML='<section class="panel"><div class="panel-head"><h3>الفترة المطلوبة</h3></div><div class="form-grid"><div class="field"><label>من تاريخ</label><input id="reportFrom" type="date" value="'+from+'"></div><div class="field"><label>إلى تاريخ</label><input id="reportTo" type="date" value="'+today+'"></div><div class="field"><label>تاريخ المركز المالي</label><input id="reportAsOf" type="date" value="'+today+'"></div></div><div class="toolbar">'+buttons+'</div><p class="muted">تقارير النشاط الحالي تعرض النشاط المحدد. التقارير الموحدة تجمع الأنشطة الحالية والمؤرشفة وتعرض تفصيل كل نشاط وإجمالي المؤسسة.</p></section><section class="panel"><div id="reportResult" class="empty">اختر التقرير المطلوب لعرضه.</div></section>';
 document.querySelectorAll("[data-report]").forEach(b=>b.onclick=async function(){
  const type=this.dataset.report,out=$("reportResult");out.textContent="جارٍ إعداد التقرير...";
  try{
   let rpc,args,cols=null;
   if(type==="trial"||type==="consolidated_trial"){
    rpc=type==="trial"?"oday_report_trial_balance":"oday_report_consolidated_trial_balance";
    args={p_organization_id:currentOrg.id,p_from:$("reportFrom").value,p_to:$("reportTo").value};
    if(type==="consolidated_trial")cols=["activity_name","is_consolidated_total","account_code","account_name","account_type","opening_debit","opening_credit","period_debit","period_credit","closing_debit","closing_credit"];
   }else if(type==="income"||type==="consolidated_income"){
    rpc=type==="income"?"oday_report_income_statement":"oday_report_consolidated_income_statement";
    args={p_organization_id:currentOrg.id,p_from:$("reportFrom").value,p_to:$("reportTo").value};
    if(type==="consolidated_income")cols=["activity_name","is_consolidated_total","account_code","account_name","account_type","amount"];
   }else{
    rpc=type==="balance"?"oday_report_balance_sheet":"oday_report_consolidated_balance_sheet";
    args={p_organization_id:currentOrg.id,p_as_of:$("reportAsOf").value};
    if(type==="consolidated_balance")cols=["activity_name","is_consolidated_total","account_code","account_name","account_type","balance"];
   }
   const r=await db.rpc(rpc,args);if(r.error)throw r.error;
   const data=Array.isArray(r.data)?r.data:(r.data?[r.data]:[]);
   if(cols)data.forEach(row=>row.is_consolidated_total=row.is_consolidated_total?"إجمالي المؤسسة":"تفصيل النشاط");
   out.innerHTML=renderTable(data,cols);
  }catch(e){out.textContent=e.message||"تعذر إعداد التقرير";}
 });
}
$("closeModal").onclick=()=>$("modal").classList.add("hidden");$("modal").onclick=e=>{if(e.target.id==="modal")$("modal").classList.add("hidden");};$("refreshBtn").onclick=async()=>{try{const orgId=currentOrg?.id;validOrganizations=await getMemberships(sessionUser);const index=validOrganizations.findIndex(x=>x.organization.id===orgId);if(index<0){window.location.reload();return;}if($("orgSwitcher"))$("orgSwitcher").value=String(index);await selectOrganization(index);}catch(error){notice(error.message||"تعذر تحديث بيانات المؤسسة والأنشطة.","error");}};$("logoutBtn").onclick=async()=>{await db.auth.signOut();window.location.replace("index.html");};db.auth.onAuthStateChange(e=>{if(e==="SIGNED_OUT")window.location.replace("index.html");});initialize().catch(e=>notice(e.message||"تعذر تحميل المؤسسة","error"));
