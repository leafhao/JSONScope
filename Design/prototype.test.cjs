const fs=require('fs'),assert=require('node:assert/strict');
const {JSDOM,VirtualConsole}=require('jsdom');
const html=fs.readFileSync(require('node:path').join(__dirname,'jsonscope-experience.html'),'utf8');
let copied='',checks=0,errors=[];
const virtualConsole=new VirtualConsole();virtualConsole.on('jsdomError',e=>errors.push(e.message));
const dom=new JSDOM(html,{runScripts:'dangerously',virtualConsole,beforeParse(w){w.TextEncoder=TextEncoder;w.structuredClone=structuredClone;Object.defineProperty(w.navigator,'clipboard',{value:{writeText:async t=>{copied=t;}}});}});
const d=dom.window.document,w=dom.window;
function click(selector){const el=d.querySelector(selector);assert.ok(el,'Missing '+selector);el.click();}
function check(condition,message){assert.ok(condition,message);checks++;}
function findNode(key){return [...d.querySelectorAll('.node')].find(n=>n.querySelector('.key')?.textContent===key);}
function editMode(mode){const el=d.querySelector('#js-edit-mode');el.value=mode;el.dispatchEvent(new w.Event('change',{bubbles:true}));}
function input(selector,text){const el=d.querySelector(selector);el.value=text;el.dispatchEvent(new w.Event('input',{bubbles:true}));}
(async()=>{
check(errors.length===0,'initial render has no JS exceptions');
check(!!findNode('debugInfos'),'debug array is visible without manual expansion');
check(findNode('key')?.textContent.includes('ruleFlag'),'array objects expose key-value directly on open');
check([...d.querySelectorAll('.node .value')].some(n=>n.textContent==='false'),'nested singleton false is visible without opening each array');
check([...d.querySelectorAll('.node .value')].some(n=>n.textContent==='null'),'nested null is visible without opening each item');
check(findNode('key')?.textContent.includes('key:'),'scalar key and value read as one key-value pair');
click('[data-action="collapse"]');check(findNode('correct').querySelector('.container-summary').textContent.includes('data:'),'collapsed object still exposes a readable summary');
click('[data-action="collapse"]');check(findNode('key')?.textContent.includes('ruleFlag'),'one action restores scan-first expansion');

check(d.querySelector('#js-content').textContent.includes('计算下面的式子'),'initial HTML preview is useful');
click('[data-action="raw"]');check(d.querySelector('#js-content').textContent.includes('原始值'),'original JSON shows original type');
const originalRaw=d.querySelector('#js-raw-value').textContent;
d.querySelector('#js-raw-value').dispatchEvent(new w.MouseEvent('dblclick',{bubbles:true,detail:2}));
check(d.querySelector('#js-edit-mode').value==='raw','double-click raw value enters raw JSON mode directly');
check(d.querySelector('#js-editor').value===originalRaw,'raw double-click retains exact quotes and escapes');
check(d.querySelector('#js-overlay').hidden,'double-click editing stays in place, no modal');
input('#js-editor','unquoted invalid JSON');check(d.querySelector('#js-apply').disabled,'raw edit validates rather than silently quoting invalid text');
click('[data-action="cancel-edit"]');check(d.querySelector('#js-raw-value').textContent===originalRaw,'cancel raw edit restores original value');

click('[data-action="preview"]');click('[data-action="edit"]');check(!!d.querySelector('#js-editor'),'inline editor, no modal');check(d.querySelector('#js-edit-mode').value==='raw','edit button uses same raw mode as double click');editMode('text');
input('#js-editor','编辑后的题干');click('[data-action="apply"]');check(d.querySelector('#js-content').textContent.includes('编辑后的题干'),'text editing applies');
click('[data-action="undo"]');check(d.querySelector('#js-content').textContent.includes('计算下面'),'undo restores original content');
click('[data-action="redo"]');check(d.querySelector('#js-content').textContent.includes('编辑后的题干'),'redo restores edit');
click('[data-tab="1"]');check(d.querySelector('#js-content').textContent.includes('示意图片'),'request tab restores its selected image node');
click('[data-action="path-menu"]');click('[data-path="js"]');await Promise.resolve();check(copied==='JSON.parse(JSON.parse(data.requestInfo).requestBody).images[0].url','real copied expression crosses both JSON strings');
click('[data-action="path-menu"]');click('[data-path="python"]');await Promise.resolve();check(copied==='json.loads(json.loads(data["requestInfo"])["requestBody"])["images"][0]["url"]','Python expression includes each parse boundary');
findNode('requestBody').click();click('[data-action="edit"]');editMode('parsed');check(d.querySelector('#js-edit-mode').value==='parsed','embedded JSON defaults to parsed editor');
input('#js-editor','{"invalid":}');check(d.querySelector('#js-editor').getAttribute('aria-invalid')==='true','invalid edit is marked');check(d.querySelector('#js-apply').disabled,'invalid edit cannot apply');
findNode('subject').click();check(d.querySelector('#js-draft-count').textContent.includes('1'),'invalid draft survives selection change');
click('[data-action="save"]');check(d.querySelector('#js-editor').value==='{"invalid":}','save jumps back to invalid draft without losing it');
input('#js-editor',JSON.stringify({subject:'数学（修改）',images:[{url:'https://images.example.test/math-page-01.jpg'}]}));click('[data-action="apply"]');check(d.querySelector('#js-node-type').textContent.includes('字符串'),'embedded edit keeps string type');
click('[data-action="save"]');check(d.querySelector('#js-save').disabled,'save clears dirty state');
click('[data-action="edit"]');editMode('parsed');input('#js-editor',JSON.stringify({subject:'再次修改'}));click('[data-action="apply"]');click('[data-action="undo"]');check(d.querySelector('#js-save').disabled,'undo back to saved state clears dirty');
input('#js-search','subject');check(d.querySelector('#js-search-count').textContent.includes('匹配'),'search shows counts');check([...d.querySelectorAll('.key')].some(n=>n.textContent==='requestInfo'),'search preserves ancestor context');
click('[data-action="clear-search"]');click('[data-action="paste"]');check(!d.querySelector('#js-overlay').hidden,'paste entry opens editable input');
input('#js-paste-input','{"x":}');click('[data-action="parse-input"]');check(d.querySelector('#js-import-error').textContent.includes('原文已保留'),'invalid paste is preserved');
input('#js-paste-input','{"hello":"world"}');click('[data-action="parse-input"]');check(d.querySelector('#js-tree').textContent.includes('hello'),'valid paste opens a document');
click('[data-close="2"]');check(d.querySelector('#js-overlay').textContent.includes('保存对'),'closing dirty doc prompts');click('[data-action="dismiss"]');check(d.querySelector('.file-tab.active').textContent.includes('粘贴'),'cancel close retains document');
check(errors.length===0,'all interactions are exception-free');console.log(JSON.stringify({checks,errors},null,2));w.close();
})().catch(e=>{console.error(e);process.exitCode=1;w.close();});
