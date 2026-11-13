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
