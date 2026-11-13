const {JSDOM}=require('jsdom');
const fs=require('node:fs');const path=require('node:path');const assert=require('node:assert/strict');
const dir=path.resolve(__dirname,'../Resources/Preview');
const dom=new JSDOM('<!doctype html><main id="content"></main>',{runScripts:'outside-only',url:'file://'+dir+'/index.html'});
dom.window.scrollTo=()=>{};
for(const f of ['purify.min.js','marked.umd.js','katex.min.js','auto-render.min.js','preview.js'])dom.window.eval(fs.readFileSync(path.join(dir,f),'utf8'));
const w=dom.window;let checks=0;
function check(v,msg){assert.ok(v,msg);checks++;}
function render(mode,text){w.renderPayload({mode,text});return w.document.querySelector('#content');}
let el=render('markdown','# 标题\n\n| A | B |\n|---|---|\n| 1 | 2 |\n\n**加粗** 和 $\\frac{1}{2}$');
check(el.querySelector('h1')?.textContent==='标题','Markdown headings');check(el.querySelector('table'),'GFM table');check(el.querySelector('strong'),'bold');check(el.querySelector('.katex'),'Markdown TeX');
el=render('html','<p>题目 <selection>学生答案</selection> $\\sqrt{2}$</p><script>window.bad=1</script><img src="javascript:alert(1)" onerror="window.bad=2"><iframe src="https://example.com"></iframe>');
check(el.querySelector('selection'),'educational selection tag');check(el.querySelector('.katex'),'HTML TeX');check(!el.querySelector('script,iframe'),'active tags removed');check(!el.innerHTML.includes('onerror')&&!el.innerHTML.includes('javascript:'),'unsafe attributes removed');check(!w.bad,'injected code did not run');
el=render('html','第1行\n<selection>答案</selection>\n$$x+\ny=2$$');check(el.querySelectorAll('br').length===2&&el.querySelector('.katex-display'),'HTML line breaks preserve multiline math');
let selectedBox=null;w.webkit={messageHandlers:{scope:{postMessage:value=>{selectedBox=value;}}}};
el=render('ocr',JSON.stringify({pages:[{id:'a',width:200,height:100,image:''},{id:'b',width:300,height:200,image:''}],boxes:[{index:0,page:'a',text:'<script>unsafe</script> 第一行',score:.95,level:'block',points:[[.1,.2],[.5,.2],[.5,.4],[.1,.4]]},{index:1,page:'a',text:'字',level:'detail',points:[[1,2],[3,2],[3,4]]},{index:2,page:'b',text:'第二页',level:'block',points:[[10,10],[20,10],[20,20]]}]}));
check(el.querySelectorAll('polygon').length===1,'OCR defaults to text regions instead of every character');
check(el.querySelector('polygon').getAttribute('points').startsWith('20,20 100,20'),'normalized OCR coordinates map to image dimensions');
el.querySelector('.ocr-list button').click();check(selectedBox?.type==='ocr-select'&&selectedBox.index===0,'OCR click sends only the validated region index');
check(el.querySelector('.ocr-details').textContent.includes('95.00%'),'OCR confidence is readable');
check(!el.querySelector('.ocr-details script')&&el.querySelector('.ocr-details').textContent.includes('<script>'),'OCR text is displayed as text without executing markup');
const levels=el.querySelector('#ocr-levels');levels.checked=true;levels.dispatchEvent(new w.Event('change'));check(el.querySelectorAll('polygon').length===2,'OCR detail layers can be enabled');
const pages=el.querySelector('select');pages.value='1';pages.dispatchEvent(new w.Event('change'));check(el.querySelectorAll('polygon').length===1&&el.querySelector('.ocr-list').textContent.includes('第二页'),'OCR pages stay separated');
el=render('text','done');check(w.selectOCRBox===null,'leaving OCR releases the old selection callback');
let stats={html:0,markdown:0,mathNodes:0};
const sample=process.argv[2];
if(sample){
 const root=JSON.parse(fs.readFileSync(sample,'utf8'));
 const stem=root.correct.data[0].stemAndAnswer;
 el=render('html',stem);check(el.querySelectorAll('.katex').length>=3,'real stem bare TeX rendered');
 const answer=root.correct.data[0].standardAnswer;
 el=render('markdown',answer);check(el.querySelectorAll('.katex').length>=8,'real answer math rendered');check(!el.querySelector('.katex-error'),'real answer no math errors');
 function walk(v){
  if(Array.isArray(v))return v.forEach(walk);
  if(v&&typeof v==='object')return Object.values(v).forEach(walk);
  if(typeof v!=='string')return;
  if(/<\/?[a-z][^>]*>/i.test(v)){el=render('html',v);stats.html++;}
  else if(/\$|^#{1,6} |```/m.test(v)){el=render('markdown',v);stats.markdown++;}
  else return;
  stats.mathNodes+=el.querySelectorAll('.katex').length;
 }
 walk(root);
}
console.log(JSON.stringify({checks,stats},null,2));
