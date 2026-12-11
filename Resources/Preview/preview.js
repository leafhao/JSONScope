const content=document.getElementById('content');
let renderVersion=0;
function textElement(tag,text){const el=document.createElement(tag);el.textContent=text;return el;}
function renderFormulaImage(img,latex){
  // Encoded placeholders may also contain plain TeX, such as a literal escaped percent sign.
  if(img.getAttribute('encode')==='encode' && /%[0-9a-f]{2}/i.test(latex) && !latex.includes('\\%')){
    try {
      latex=decodeURIComponent(latex).trim();
    } catch(error) {
      if(!(error instanceof URIError))throw error;
      img.replaceWith(textElement('code',latex));
      return;
    }
  }
  const delimiters=[['$$','$$'],['\\[','\\]'],['\\(','\\)'],['$','$']];
  const pair=delimiters.find(([left,right])=>latex.length>left.length+right.length && latex.startsWith(left) && latex.endsWith(right));
  if(pair)latex=latex.slice(pair[0].length,-pair[1].length).trim();
  const formula=document.createElement('span');
  try{katex.render(latex,formula,{throwOnError:true,trust:false,strict:'ignore',maxExpand:500,maxSize:15});img.replaceWith(formula);}
  catch{img.replaceWith(textElement('code',latex));}
}
function preserveLineBreaks(holder){
  const walker=document.createTreeWalker(holder,NodeFilter.SHOW_TEXT);
  const nodes=[];while(walker.nextNode())nodes.push(walker.currentNode);
  for(const node of nodes){
    if(node.parentElement.closest('pre,code,.katex') || !node.data.includes('\n'))continue;
    const fragment=document.createDocumentFragment();
    node.data.split(/\r?\n/).forEach((line,index)=>{
      if(index)fragment.append(document.createElement('br'));
      fragment.append(document.createTextNode(line));
    });
    node.replaceWith(fragment);
  }
}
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
    html=html.replace(/JSONSCOPEMATHTOKEN(\d+)END/g,(_,i)=>math[Number(i)]);
    const holder=document.createElement('div');
    holder.innerHTML=DOMPurify.sanitize(html,{
      ADD_TAGS:['selection'],
      ADD_ATTR:(attribute,tag)=>attribute==='encode' && tag==='img',
      FORBID_TAGS:['script','iframe','object','embed','form','input','button','link','meta','style','video','audio'],
      FORBID_ATTR:['srcset']
    });
    // Only explicit web/data image URLs can be loaded from arbitrary document markup.
    holder.querySelectorAll('img').forEach(img=>{
      const src=(img.getAttribute('src')||'').trim();
      if(!/^(https?:\/\/|data:image\/)/i.test(src)){
        img.removeAttribute('src');
        const latex=img.getAttribute('data-latex')?.trim();
        if(latex){renderFormulaImage(img,latex);return;}
      }
      img.referrerPolicy='no-referrer';img.loading='lazy';
      img.addEventListener('error',()=>{img.alt='图片加载失败';});
    });
    content.append(holder);
    renderMathInElement(holder,{delimiters:[{left:'$$',right:'$$',display:true},{left:'\\[',right:'\\]',display:true},{left:'\\(',right:'\\)',display:false},{left:'$',right:'$',display:false}],throwOnError:false,trust:false,strict:'ignore',maxExpand:500,maxSize:15});
    renderBareMath(holder);
    // Preserve newlines in inline fragments without changing attributes such as data-latex.
    if(payload.mode==='html'&&source.includes('\n')&&!/<(?:p|div|table|ul|ol|li|pre|br|h[1-6])\b/i.test(source))preserveLineBreaks(holder);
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
