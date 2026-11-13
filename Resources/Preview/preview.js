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
  const version=++renderVersion;content.querySelectorAll('img').forEach(img=>img.removeAttribute('src'));content.replaceChildren();window.scrollTo(0,0);
  if(payload.notice){const notice=textElement('div',payload.notice);notice.className='notice';content.append(notice);}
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

window.setImageZoom=function(value){
  const wrap=content.querySelector('.image-wrap'),img=wrap?.querySelector('img');if(!img)return;
  if(value==='fit'){wrap.classList.remove('actual');img.style.width='';img.style.maxWidth='';img.style.maxHeight='';return;}
  const scale=Math.max(25,Math.min(300,Number(value)))/100;
  wrap.classList.add('actual');img.style.width=(img.naturalWidth*scale)+'px';img.style.maxWidth='none';img.style.maxHeight='none';
};
