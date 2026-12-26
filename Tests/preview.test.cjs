const {JSDOM}=require('jsdom');
const fs=require('node:fs');const path=require('node:path');const assert=require('node:assert/strict');
const dir=path.resolve(__dirname,'../Resources/Preview');
// Verify the actual offline assets, since npm upgrades alone don't change the app.
const modules=path.resolve(__dirname,'../node_modules');
function checkAsset(source, target=path.basename(source)){
 const expected=fs.readFileSync(path.join(modules,source));
 assert.ok(expected.equals(fs.readFileSync(path.join(dir,target))), 'Outdated bundled asset: '+target);
}
for(const source of ['dompurify/dist/purify.min.js','marked/lib/marked.umd.js',
 'katex/dist/katex.min.js','katex/dist/katex.min.css','katex/dist/contrib/auto-render.min.js']){
 checkAsset(source);
}
for(const font of fs.readdirSync(path.join(modules,'katex/dist/fonts'))){
 checkAsset('katex/dist/fonts/'+font,'fonts/'+font);
}
for(const name of ['DOMPurify','Marked','KaTeX']){
 checkAsset(name.toLowerCase()+'/LICENSE','../Licenses/'+name+'.txt');
}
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
el=render('html','答案是 <img encode="encode" data-latex="3.9" />。');
check(el.querySelector('.katex annotation')?.textContent==='3.9'&&!el.querySelector('img'),'source-free formula image renders the data-latex value inline');
el=render('html','<img encode="encode" data-latex="39%20%5Cdiv%2010%20%5Ctimes%20100%5C%25%20%20" /></br></br>=</br></br>=');
check(el.querySelector('.katex annotation')?.textContent===String.raw`39 \div 10 \times 100\%`,'encoded data-latex is decoded once before KaTeX parses percent signs');
check(el.querySelector('.katex-html')?.textContent.includes('39÷10×100%')&&el.querySelectorAll('br').length===4&&el.firstElementChild.lastChild.textContent==='=','encoded stem displays the complete formula and leaves the answer lines');
el=render('html',String.raw`<img data-latex="100\%25"><img encode="encode" data-latex="39%20%ZZ">`);
check(el.querySelector('.katex annotation')?.textContent===String.raw`100\%25`,'unmarked plain LaTeX keeps literal percent signs');
check(el.querySelector('code')?.textContent==='39%20%ZZ','malformed encoding falls back to intact source text');
el=render('html','<img src=" " data-latex="\\(\\dfrac{1}{\n2}\\)"><img src="https://example.com/figure.png" data-latex="x"><img src="data:image/png;base64,AA==" data-latex="y">');
check(el.querySelectorAll('.katex').length===1&&el.querySelector('.katex .mfrac'),'blank source accepts multiline TeX and optional delimiters');
check(el.querySelectorAll('img').length===2&&!!el.querySelector('img[src="https://example.com/figure.png"]')&&!!el.querySelector('img[src^="data:image/png;"]'),'linked and embedded images take priority over data-latex');
el=render('html','<img data-latex="\\invalidcommand{&lt;b&gt;x&lt;/b&gt;}"><p>后续内容</p>');
check(el.querySelector('code')?.textContent==='\\invalidcommand{<b>x</b>}'&&!el.querySelector('b')&&el.querySelector('p')?.textContent==='后续内容','invalid TeX falls back to literal text without breaking surrounding HTML');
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
