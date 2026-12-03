'use strict';
const queries=JSON.parse(document.getElementById('queries').textContent);
const allKeys=studies.flatMap(s=>s.keys);
const cards=new Map(), boards=[], tabs=[];
const el=id=>document.getElementById(id);
let area=0, position=0, presenting=false, generation=0;
const moneyless=new Intl.NumberFormat();
function addSelect(card, name, label, choices) {
  const wrapper=document.createElement('label'), input=document.createElement('select');
  wrapper.append(document.createTextNode(label),input);
  for(const [value,title] of choices) input.add(new Option(title,value));
  card.node.querySelector('.filters').append(wrapper);
  card.filters[name]=input;input.onchange=()=>{
    draw(card);
    if(motionEnabled()){
      const surface=card.node.querySelector('.visual');
      surface.getAnimations().forEach(a=>a.cancel());
      surface.animate([{opacity:.68,translate:'0 3px'},{opacity:1,translate:'0 0'}],{duration:260,easing:'ease-out'});
    }
  };
}
function createControls(card) {
  const {rows,key}=card;
  card.node.querySelector('.filters').replaceChildren();card.filters={};
  const names={route:'Route',drive_id:'Drive',speed_band:'Speed band',jerk_rank:'Peak rank'};
  for(const [field,label] of Object.entries(names)){
    if(!rows.some(r=>field in r)) continue;
    const choices=[...new Set(rows.map(r=>r[field]).filter(v=>v!=null).map(String))].sort((a,b)=>a.localeCompare(b,undefined,{numeric:true}));
    addSelect(card,field,label,[['','All'],...choices.map(v=>[v,v])]);
  }
  if(rows.some(r=>'drive_id' in r)) addSelect(card,'limit','Drive limit',[['10','Top 10'],['20','Top 20'],['60','Top 60'],['all','All drives']]);
  const metrics=key==='A1.4'?['equal_drive_mean_view_range_m','equal_drive_mean_lateral_accel']:
    key==='A2.3'?['mean_absolute_error_nm','rmse_nm','signed_mean_error_nm']:[];
  if(metrics.length)addSelect(card,'metric','Measure',metrics.map(m=>[m,measures[m][0]]));
  if(key==='A3.3')addSelect(card,'radar','Display',[['shares','Share of samples'],['counts','Sample count']]);
}
function showTable(card) {
  const box=card.node.querySelector('.tablebox'), rows=card.shown;
  box.replaceChildren();
  card.node.querySelector('.result-meta span').textContent=moneyless.format(rows.length)+' displayed / '+moneyless.format(card.rows.length)+' SQL rows';
  if(!rows.length)return;
  const cols=Object.keys(rows[0]),table=document.createElement('table'),head=table.createTHead().insertRow();
  for(const col of cols){const th=document.createElement('th');th.scope='col';th.textContent=col;head.append(th)}
  const body=table.createTBody();
  for(const row of rows){const tr=body.insertRow();for(const col of cols)tr.insertCell().textContent=row[col]??'NULL'}
  box.append(table);
}
function setMessage(card,text,kind) {
  const msg=card.node.querySelector('.pending');msg.textContent=text;msg.hidden=!text;msg.dataset.kind=kind||'';
}
function isVisible(card) {return !boards[area].hidden && studies[area].keys.includes(card.key) && !card.node.hidden}
function draw(card) {
  if(!card.rows||!isVisible(card))return;
  reflectFilters(card);
  const {key,node,filters}=card, metric=filters.metric?.value||charts[key].metric;
  const rows=displayRows(card.rows,filters,metric);card.shown=rows;
  const plot=node.querySelector('.plot'), insight=node.querySelector('.readout');
  insight.hidden=false;insight.querySelector('p').textContent=readout(key,rows,metric);
  if(!node.querySelector('.result').hidden)showTable(card);
  if(!rows.some(r=>hasValue(r[metric]))){
    if(plot.data)Plotly.purge(plot);plot.style.height='';
    setMessage(card,rows.length?'No valid measurements for this selection.':'No rows match these filters.');return;
  }
  setMessage(card,'');
  const {traces,layout}=makeFigure(key,rows,metric,{radar:filters.radar?.value},presenting,card.rows);
  Plotly.react(plot,traces,layout,{responsive:true,displaylogo:false,scrollZoom:false,
    modeBarButtonsToRemove:['select2d','lasso2d','autoScale2d'],toImageButtonOptions:{filename:'DriveLab_'+key,scale:2}});
}
function evidenceSwitch(card,which){
  const method=card.node.querySelector('.method'),result=card.node.querySelector('.result');
  const show=which==='method'?method.hidden:result.hidden;
  method.hidden=!(which==='method'&&show);result.hidden=!(which==='result'&&show);
  card.node.querySelector('.view-sql').setAttribute('aria-expanded',String(!method.hidden));
  card.node.querySelector('.view-rows').setAttribute('aria-expanded',String(!result.hidden));
  if(!result.hidden&&card.rows)showTable(card);
}
function createCard(key){
  const node=el('chart-template').content.firstElementChild.cloneNode(true);
  const card={key,node,rows:null,shown:[],filters:{},job:null,loaded:0};
  const q=queries[key],spec=charts[key];
  node.querySelector('.qid').textContent='SQL '+key;
  node.querySelector('.chart-type').textContent=spec.kind;
  node.querySelector('h3').textContent=spec.title;node.querySelector('.question').textContent=q.question;
  const plot=node.querySelector('.plot');plot.setAttribute('aria-label',spec.title);
  const dl=node.querySelector('dl');
  for(const [prefix,label] of [['Techniques','Techniques'],['Purpose','Why it matters'],['Logic','How it works'],['Interpretation','Interpretation']]){
    const line=q.notes.split('\n').find(s=>s.startsWith(prefix+':'));
    if(line){const term=document.createElement('dt'),def=document.createElement('dd');term.textContent=label;def.textContent=line.slice(prefix.length+1).trim();dl.append(term,def)}
  }
  const sql=node.querySelector('.sql');
  sql.append(highlightSQL(q.sql));
  node.querySelector('.code-title').textContent=key+'.sql';
  const copy=node.querySelector('.copy');
  copy.onclick=()=>copySQL(copy,sql,q.sql);
  node.querySelector('.reset').onclick=()=>{
    for(const select of Object.values(card.filters))select.selectedIndex=0;
    draw(card);
  };
  for(const [button,panel] of [['.view-sql','.method'],['.view-rows','.result']]){
    const id=key.replace('.','-')+panel.replace('.','-');
    node.querySelector(panel).id=id;
    node.querySelector(button).setAttribute('aria-controls',id);
  }
  node.querySelector('.download').href='/api/export/'+key;
  node.querySelector('.view-sql').onclick=()=>evidenceSwitch(card,'method');
  node.querySelector('.view-rows').onclick=()=>evidenceSwitch(card,'result');
  node.querySelector('.reload').onclick=()=>load(card,true);
  node.querySelector('.view-rows').disabled=true;
  return card;
}
async function json(url,options){
  const response=await fetch(url,options);
  const payload=await response.json();if(!response.ok)throw Error(payload.error||'Request failed.');
  return payload;
}
async function load(card,refresh=false) {
  if(card.job)return card.job;
  if(!refresh&&card.rows&&Date.now()/1000-card.loaded<3600){draw(card);return}
  const {node,key}=card;
  card.job=(async()=>{
    const retry=node.querySelector('.reload');retry.disabled=true;
    try{
      setMessage(card,'Reading MySQL… The first run can take a few minutes.');
      if(refresh)await json('/api/refresh/'+key,{method:'POST'});
      const result=await json('/api/chart/'+key);
      const previous=Object.fromEntries(Object.entries(card.filters).map(([k,s])=>[k,s.value]));
      card.rows=result.rows;card.loaded=result.loaded;
      createControls(card);
      for(const [k,v] of Object.entries(previous))if(card.filters[k]&&[...card.filters[k].options].some(o=>o.value===v)) card.filters[k].value=v;
      node.querySelector('.view-rows').disabled=false;
      node.querySelector('.stamp').textContent='MySQL · '+moneyless.format(card.rows.length)+' result rows · Queried '+new Date(card.loaded*1000).toLocaleTimeString();
      draw(card);
    }catch(e){
      card.rows=null;node.querySelector('.filters').replaceChildren();node.querySelector('.reset').disabled=true;
      node.querySelector('.readout').hidden=true;node.querySelector('.result').hidden=true;
      node.querySelector('.view-rows').setAttribute('aria-expanded','false');node.querySelector('.view-rows').disabled=true;
      node.querySelector('.stamp').textContent='Query unavailable · '+key;
      const plot=node.querySelector('.plot');if(plot.data)Plotly.purge(plot);
      setMessage(card,e.message+' Use Reload to retry.','error');
    }finally{retry.disabled=false;card.job=null}
  })();
  return card.job;
}
async function update() {
  const current=++generation, study=studies[area];
  document.body.classList.toggle('presenting',presenting);
  boards.forEach((b,i)=>{b.hidden=i!==area;tabs[i].setAttribute('aria-current',String(i===area))});
  const nav=el('areas');
  nav.style.setProperty('--active',area);
  nav.style.setProperty('--col',area%2);
  nav.style.setProperty('--row',Math.floor(area/2));
  el('section-label').textContent='MEMBER '+String(area+1).padStart(2,'0')+' OF 04';
  el('section-title').textContent=study.title;
  el('present').innerHTML=presenting?'Exit presentation <span aria-hidden="true">×</span>':'Present <span aria-hidden="true">↗</span>';
  el('present').setAttribute('aria-pressed',String(presenting));
  document.querySelector('.pager').hidden=!presenting;
  el('position').textContent=(position+1)+' / '+allKeys.length;
  el('prev').disabled=position===0;el('next').disabled=position===allKeys.length-1;
  for(const key of study.keys)cards.get(key).node.hidden=presenting&&key!==allKeys[position];
  const keys=presenting?[allKeys[position]]:study.keys;
  for(const key of keys){if(current!==generation)return;await load(cards.get(key))}
}
function move(delta){
  if(!presenting)return;
  const next=position+delta;if(next<0||next>=allKeys.length)return;
  position=next;area=studies.findIndex(s=>s.keys.includes(allKeys[position]));update();window.scrollTo(0,0);
}
function togglePresentation(){
  if(!presenting)position=allKeys.indexOf(studies[area].keys[0]);
  presenting=!presenting;update();window.scrollTo(0,0);el('present').focus({preventScroll:true});
}
// Each analysis has a small, locally drawn instrument icon.
const instrumentPaths=[
  '<path d="m6 3-3 18m15-18 3 18M12 3v3m0 4v3m0 4v4"/>',
  '<rect x="2" y="6" width="17" height="12" rx="3"/><path d="M22 10v4m-11-6-3 5h5l-3 4"/>',
  '<circle cx="12" cy="12" r="8.5"/><circle cx="12" cy="12" r="5"/><path d="m12 12 7-7"/><circle cx="9" cy="13" r="1"/>',
  '<path d="M2 13h5l3-8 4 15 3-10 2 3h3"/>'
];
for(const [i,study] of studies.entries()){
  const tab=document.createElement('button');tab.type='button';tab.className='area';
  tab.innerHTML='<span class="ico" aria-hidden="true"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round">'+instrumentPaths[i]+'</svg></span><span><small class="tab-member"></small><strong></strong></span>';
  tab.querySelector('small').textContent='Member 0'+(i+1);
  tab.querySelector('strong').textContent=study.name;
  tab.onclick=()=>{
    const heading=document.querySelector('.section-head');
    const returnToHeading=heading.getBoundingClientRect().bottom<el('areas').getBoundingClientRect().bottom;
    area=i;position=allKeys.indexOf(study.keys[0]);update();
    if(returnToHeading)heading.scrollIntoView({block:'start',behavior:motionEnabled()?'smooth':'instant'});
  };
  el('areas').append(tab);tabs.push(tab);
  const board=document.createElement('div');board.className='board';board.hidden=true;
  for(const key of study.keys){const card=createCard(key);cards.set(key,card);board.append(card.node)}
  boards.push(board);el('panels').append(board);
}
el('present').onclick=togglePresentation;el('prev').onclick=()=>move(-1);el('next').onclick=()=>move(1);
document.addEventListener('keydown',e=>{
  if(!presenting||e.altKey||e.ctrlKey||e.metaKey||e.target.closest('input, select, textarea, pre, .tablebox, .js-plotly-plot'))return;
  if(e.key==='Escape')togglePresentation();
  if(e.key==='ArrowLeft'||e.key==='ArrowRight'){e.preventDefault();move(e.key==='ArrowLeft'?-1:1)}
});
async function checkStatus(){
  const status=el('status');
  try{const d=await json('/api/status');status.textContent='MySQL connected';status.title=d.db+' · MySQL '+d.version;status.dataset.kind='good'}
  catch(e){status.textContent='MySQL unavailable';status.title=e.message;status.dataset.kind='bad'}
}
checkStatus();update();
