const content=document.getElementById('content');
let renderVersion=0;
function textElement(tag,text){const el=document.createElement(tag);el.textContent=text;return el;}
function renderBareMath(holder){
  // Some educational logs carry TeX without dollar delimiters, interleaved with Chinese.
  const walker=document.createTreeWalker(holder,NodeFilter.SHOW_TEXT);
  const nodes=[];while(walker.nextNode())nodes.push(walker.currentNode);
  for(const node of nodes){
    if(node.parentElement.closest('pre,code,.katex,script,style'))continue;
    if(!/\\(?:sqrt|frac|dfrac|tfrac|times|div|sum|int|textcircled|pi|alpha|beta|theta|begin)\b/.test(node.textContent))continue;
    const fragment=document.createDocumentFragment();
    for(const piece of node.textContent.split(/([\u3400-\u9fff，。；：！？\n]+)/)){
      if(/\\(?:sqrt|frac|dfrac|tfrac|times|div|sum|int|textcircled|pi|alpha|beta|theta|begin)\b/.test(piece)){
        const span=document.createElement('span');
        try{katex.render(piece.trim(),span,{throwOnError:true,trust:false,strict:'ignore',maxExpand:500,maxSize:15});fragment.append(span);}
        catch{fragment.append(document.createTextNode(piece));}
      }else fragment.append(document.createTextNode(piece));
    }
    node.replaceWith(fragment);
  }
}
function renderPayload(payload){
  window.selectOCRBox=null;
  const version=++renderVersion;content.querySelectorAll('img').forEach(img=>img.removeAttribute('src'));content.replaceChildren();window.scrollTo(0,0);
  if(payload.notice){const notice=textElement('div',payload.notice);notice.className='notice';content.append(notice);}
  if(payload.mode==='ocr'){renderOCR(payload.text);return;}
  if(payload.mode==='image'){
    const wrap=document.createElement('div');wrap.className='image-wrap';
    const info=textElement('div','正在加载图片…');info.className='image-info';
    const img=new Image();img.referrerPolicy='no-referrer';img.alt='图片预览';
    img.onload=()=>{if(version===renderVersion)info.textContent=`${img.naturalWidth} × ${img.naturalHeight} px · 点击图片切换原始尺寸`;};
    img.onerror=()=>{if(version===renderVersion){info.textContent='图片未能加载。链接可能已失效、需要内网或返回的不是图片。';wrap.append(textElement('div','可使用预览上方的「重试」或「原图」检查链接。'));}};
    img.onclick=()=>wrap.classList.toggle('actual');
    wrap.append(img,info);content.append(wrap);img.src=payload.text;return;
  }
  if(payload.mode==='html'||payload.mode==='markdown'){
    // Protect TeX before Markdown handles backslashes, underscores and asterisks.
    const math=[];
    let source=payload.text;
    source=source.replace(/\$\$[\s\S]+?\$\$|\\\[[\s\S]+?\\\]|\\\([\s\S]+?\\\)|\$(?!\s)[^$\n]+?\$/g,m=>{math.push(m);return `JSONSCOPEMATHTOKEN${math.length-1}END`;});
    let html=payload.mode==='markdown'?marked.parse(source,{gfm:true,breaks:true}):source;
    // Inline HTML fragments in logs often use literal newlines rather than <br>.
    if(payload.mode==='html'&&!/<(?:p|div|table|ul|ol|li|pre|br|h[1-6])\b/i.test(source))html=html.replace(/\r?\n/g,'<br>');
    html=html.replace(/JSONSCOPEMATHTOKEN(\d+)END/g,(_,i)=>math[Number(i)]);
    const holder=document.createElement('div');
    holder.innerHTML=DOMPurify.sanitize(html,{ADD_TAGS:['selection'],FORBID_TAGS:['script','iframe','object','embed','form','input','button','link','meta','style','video','audio'],FORBID_ATTR:['srcset']});
    // Only explicit web/data image URLs can be loaded from arbitrary document markup.
    holder.querySelectorAll('img').forEach(img=>{const s=img.getAttribute('src')||'';if(!/^(https?:\/\/|data:image\/)/i.test(s))img.removeAttribute('src');img.referrerPolicy='no-referrer';img.loading='lazy';img.addEventListener('error',()=>{img.alt='图片加载失败';});});
    content.append(holder);
    renderMathInElement(holder,{delimiters:[{left:'$$',right:'$$',display:true},{left:'\\[',right:'\\]',display:true},{left:'\\(',right:'\\)',display:false},{left:'$',right:'$',display:false}],throwOnError:false,trust:false,strict:'ignore',maxExpand:500,maxSize:15});
    renderBareMath(holder);
    return;
  }
  content.append(textElement('pre',payload.text));
}
window.renderPayload=renderPayload;

function renderOCR(source){
  let data;try{data=JSON.parse(source);}catch{content.append(textElement('p','OCR 数据无法解析'));return;}
  const pages=data.pages||[],boxes=data.boxes||[];let page=pages.find(p=>p.id===data.selectedPage)||pages[0],selected=-1,showDetails=false,scale=1;
  const tools=document.createElement('div');tools.className='ocr-controls';
  const select=document.createElement('select');select.setAttribute('aria-label','OCR 页面');pages.forEach((p,i)=>{const o=textElement('option',`第 ${i+1} 页`);o.value=String(i);select.append(o);});select.value=String(Math.max(0,pages.indexOf(page)));tools.append(select);
  const levels=document.createElement('input');levels.type='checkbox';levels.id='ocr-levels';const label=textElement('label','全部层级');label.prepend(levels);tools.append(label);
  const count=textElement('span','');tools.append(count);content.append(tools);
  const viewport=document.createElement('div');viewport.className='ocr-viewport';const stage=document.createElement('div');stage.className='ocr-stage';viewport.append(stage);content.append(viewport);
  const details=textElement('div','点击识别框查看文字、置信度，并定位左侧 JSON。');details.className='ocr-details';details.setAttribute('aria-live','polite');content.append(details);
  const list=document.createElement('div');list.className='ocr-list';content.append(list);
  function pick(index,notify=true){
    selected=index;const box=boxes.find(b=>b.index===index);if(!box)return;
    stage.querySelectorAll('polygon').forEach(p=>p.classList.toggle('selected',Number(p.dataset.index)===index));list.querySelectorAll('button').forEach(b=>b.classList.toggle('selected',Number(b.dataset.index)===index));
    details.replaceChildren(textElement('strong',`区域 ${index+1}`),textElement('pre',box.text));
    if(typeof box.score==='number')details.append(textElement('span',`置信度：${(box.score>1?box.score:box.score*100).toFixed(2)}%`));
    else details.append(textElement('span','置信度：原数据未提供'));
    if(notify)window.webkit?.messageHandlers?.scope?.postMessage({type:'ocr-select',index});
  }
  window.selectOCRBox=index=>pick(index,false);
  function draw(){
    stage.replaceChildren();list.replaceChildren();if(!page)return;
    const visible=boxes.filter(b=>b.page===page.id&&(showDetails||b.level!=='detail'));
    const actual=visible.length?visible:boxes.filter(b=>b.page===page.id);count.textContent=`${actual.length} 个区域`;
    let width=Number(page.width)||Math.max(1,...actual.flatMap(b=>b.points.map(p=>p[0]))),height=Number(page.height)||Math.max(1,...actual.flatMap(b=>b.points.map(p=>p[1])));
    const svg=document.createElementNS('http://www.w3.org/2000/svg','svg');svg.setAttribute('viewBox',`0 0 ${width} ${height}`);svg.setAttribute('aria-label','OCR 识别框');stage.style.aspectRatio=`${width}/${height}`;stage.style.width=`${scale*100}%`;
    if(/^(https?:\/\/|data:image\/)/i.test(page.image||'')){
      const img=new Image();img.referrerPolicy='no-referrer';img.alt='OCR 原图';
      img.onload=()=>{if(!page.width||!page.height){width=img.naturalWidth;height=img.naturalHeight;svg.setAttribute('viewBox',`0 0 ${width} ${height}`);stage.style.aspectRatio=`${width}/${height}`;paint();}};
      img.onerror=()=>{const error=textElement('div','原图加载失败，可通过「关联图片…」选择本地图片。');error.className='ocr-image-error';viewport.prepend(error);};img.src=page.image;stage.append(img);
    }else{const info=textElement('div','尚未关联原图：可通过上方「关联图片…」选择图片。识别框仍可点击。');info.className='ocr-image-error';stage.append(info);}
    stage.append(svg);
    function paint(){svg.replaceChildren();for(const box of actual){
      const polygon=document.createElementNS('http://www.w3.org/2000/svg','polygon'),normalized=box.points.every(p=>p[0]>=0&&p[0]<=1&&p[1]>=0&&p[1]<=1);
      polygon.setAttribute('points',box.points.map(p=>`${p[0]*(normalized?width:1)},${p[1]*(normalized?height:1)}`).join(' '));polygon.dataset.index=String(box.index);polygon.setAttribute('tabindex','0');polygon.setAttribute('role','button');polygon.setAttribute('aria-label',`识别框 ${box.index+1}：${box.text.slice(0,70)}`);
      polygon.addEventListener('click',()=>pick(box.index));polygon.addEventListener('keydown',e=>{if(e.key==='Enter'||e.key===' '){e.preventDefault();pick(box.index);}});svg.append(polygon);
    }}paint();
    for(const box of actual){const button=textElement('button',`${box.index+1}. ${box.text.slice(0,100)}`);button.dataset.index=String(box.index);button.addEventListener('click',()=>pick(box.index));list.append(button);}
    if(selected>=0)pick(selected,false);
  }
  select.onchange=()=>{page=pages[Number(select.value)];selected=-1;window.webkit?.messageHandlers?.scope?.postMessage({type:'ocr-page',page:page.id});draw();};levels.onchange=()=>{showDetails=levels.checked;draw();};
  for(const [title,change] of [['−',-.25],['＋',.25],['适合窗口',0]]){const button=textElement('button',title);button.onclick=()=>{scale=change?Math.max(.5,Math.min(3,scale+change)):1;stage.style.width=`${scale*100}%`;};tools.append(button);}
  draw();
}

window.setImageZoom=function(value){
  const wrap=content.querySelector('.image-wrap'),img=wrap?.querySelector('img');if(!img)return;
  if(value==='fit'){wrap.classList.remove('actual');img.style.width='';img.style.maxWidth='';img.style.maxHeight='';return;}
  const scale=Math.max(25,Math.min(300,Number(value)))/100;
  wrap.classList.add('actual');img.style.width=(img.naturalWidth*scale)+'px';img.style.maxWidth='none';img.style.maxHeight='none';
};
