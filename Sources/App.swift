import AppKit
import WebKit

final class AppDelegate:NSObject,NSApplicationDelegate,NSMenuItemValidation {
    var controllers:[ViewerController]=[]
    var importSheet:TextSheet?
    var quitting=false
    func applicationDidFinishLaunching(_ notification:Notification){
        installMenus();NSApp.setActivationPolicy(.regular)
        if controllers.isEmpty{newWindow(nil)};NSApp.activate(ignoringOtherApps:true)
    }
    func configure(_ c:ViewerController){
        c.onOpenFiles={[weak self] urls in self?.openFiles(urls)}
        c.onPaste={[weak self] in self?.pasteJSON(nil)}
        c.onRepair={[weak self,weak c] text in if let c{self?.showJSONInput(initial:text,owner:c)}}
        c.onOpenData={[weak self,weak c] data,name in guard let self else{return};let target=self.target();target.externalImageReferences=c?.imageReferences() ?? [:];target.load(data:data,name:name);target.showWindow(nil)}
        controllers.append(c)
        NotificationCenter.default.addObserver(forName:NSWindow.willCloseNotification,object:c.window,queue:.main){[weak self,weak c] _ in self?.controllers.removeAll{$0 === c}}
    }
    var active:ViewerController?{controllers.first{$0.window===NSApp.keyWindow || $0.window===NSApp.keyWindow?.sheetParent} ?? controllers.last}
    func target()->ViewerController {
        if let c=active,c.jsonDocument==nil,c.sourceURL==nil,!c.isLoading,c.window?.attachedSheet==nil{return c}
        let other=active?.window
        let c=ViewerController();configure(c)
        if let other,other.isVisible{other.addTabbedWindow(c.window!,ordered:.above)}
        c.showWindow(nil);return c
    }
    @objc func newWindow(_ sender:Any?){let c=ViewerController();configure(c);c.showWindow(nil)}
    @objc func openPanel(_ sender:Any?){if let active{active.openFile()}else{newWindow(nil);active?.openFile()}}
    func openFiles(_ urls:[URL]){for url in urls{let c=target();c.load(url:url);c.showWindow(nil)};NSApp.activate(ignoringOtherApps:true)}
    func application(_ sender:NSApplication,openFiles filenames:[String]){openFiles(filenames.map{URL(fileURLWithPath:$0)});sender.reply(toOpenOrPrint:.success)}
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool{if !flag{newWindow(nil)};return true}
    @objc func pasteJSON(_ sender:Any?){
        let text=NSPasteboard.general.string(forType:.string) ?? ""
        if text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty{inputJSON(nil);return}
        let c=target();c.load(data:Data(text.utf8),name:"粘贴的 JSON");c.showWindow(nil)
    }
    @objc func paste(_ sender:Any?){pasteJSON(sender)}
    @objc func inputJSON(_ sender:Any?){showJSONInput(initial:"",owner:target())}
    func showJSONInput(initial:String,owner:ViewerController){
        guard let parent=owner.window,parent.attachedSheet==nil else{return}
        let sheet=TextSheet(title:"输入或修正 JSON",modeTitles:["JSON 文本"],texts:[initial],hints:["按 ⌘V 粘贴或直接编辑。原文会保留，校验通过后打开。"],applyTitle:"解析并打开")
        owner.inputSheet=sheet
        sheet.submit={[weak owner] text,_,done in
            DispatchQueue.global(qos:.userInitiated).async {
                let result=Result{try JSONDocument.open(data:Data(text.utf8),name:"粘贴的 JSON")}
                DispatchQueue.main.async {
                    switch result {
                    case .failure(let error):done(error)
                    case .success:
                        done(nil);DispatchQueue.main.async{owner?.load(data:Data(text.utf8),name:"粘贴的 JSON");owner?.showWindow(nil)}
                    }
                }
            }
        }
        sheet.finished={[weak owner] in owner?.inputSheet=nil};sheet.begin(on:parent)
    }
    var focusedEditor:NSTextView? {
        guard let text=NSApp.keyWindow?.firstResponder as? NSTextView,text.isEditable else{return nil};return text
    }
    @objc func pasteAction(_ sender:Any?){if let text=focusedEditor{text.paste(sender)}else{pasteJSON(sender)}}
    @objc func undoAction(_ sender:Any?){if let text=focusedEditor{text.undoManager?.undo()}else{active?.undoDocument(sender)}}
    @objc func redoAction(_ sender:Any?){if let text=focusedEditor{text.undoManager?.redo()}else{active?.redoDocument(sender)}}
    func validateMenuItem(_ item:NSMenuItem)->Bool {
        if item.action == #selector(copyPath){item.title=active?.pathCopyTitle ?? "复制路径";return active?.currentNode != nil && active?.currentNode?.groupStart==nil}
        if item.action == #selector(undoAction){return focusedEditor.map{$0.undoManager?.canUndo ?? false} ?? (!(active?.undoEdits.isEmpty ?? true) && !(active?.isWorking ?? true))}
        if item.action == #selector(redoAction){return focusedEditor.map{$0.undoManager?.canRedo ?? false} ?? (!(active?.redoEdits.isEmpty ?? true) && !(active?.isWorking ?? true))}
        if item.action == #selector(save) || item.action == #selector(saveAs){return active?.jsonDocument != nil}
        if item.action == #selector(applyDraft){return active?.currentNode.flatMap{active?.drafts[$0.identity]} != nil && !(active?.isWorking ?? true)}
        if item.action == #selector(goBack){return (active?.historyIndex ?? 0)>0}
        if item.action == #selector(goForward){return (active?.historyIndex ?? 0)+1<(active?.history.count ?? 0)}
        if item.action == #selector(editNode){return active?.currentNode != nil && active?.currentNode?.groupStart==nil && !(active?.isWorking ?? true)}
        return true
    }
    @objc func copyAction(_ sender:Any?){if let text=NSApp.keyWindow?.firstResponder as? NSTextView{text.copy(sender)}else{active?.copyValue()}}
    @objc func applyDraft(_ sender:Any?){active?.applyCurrentDraft()}
    @objc func goBack(_ sender:Any?){active?.goBack()}
    @objc func goForward(_ sender:Any?){active?.goForward()}
    @objc func toggleTree(_ sender:Any?){active?.toggleTree()}
    @objc func toggleDensity(_ sender:Any?){active?.toggleDensity()}
    @objc func expandTree(_ sender:Any?){active?.collapseTree()}
    @objc func quickLook(_ sender:Any?){active?.showQuickPreview()}
    @objc func save(_ sender:Any?){active?.saveDocument()}
    @objc func saveAs(_ sender:Any?){active?.saveAsDocument()}
    @objc func editNode(_ sender:Any?){active?.editNode()}
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {
        guard !quitting else{return .terminateCancel}
        if controllers.contains(where:{$0.isWorking || $0.window?.attachedSheet != nil}){NSSound.beep();return .terminateCancel}
        let dirty=controllers.filter{$0.hasUnsavedChanges}
        guard !dirty.isEmpty else{return .terminateNow}
        quitting=true
        func confirm(_ index:Int){
            if index==dirty.count{quitting=false;sender.reply(toApplicationShouldTerminate:true);return}
            dirty[index].confirmUnsaved{accepted in
                if accepted{confirm(index+1)}else{self.quitting=false;sender.reply(toApplicationShouldTerminate:false)}
            }
        }
        DispatchQueue.main.async{confirm(0)};return .terminateLater
    }
    @objc func find(_ sender:Any?){active?.focusSearch()}
    @objc func export(_ sender:Any?){active?.exportNode()}
    @objc func copyValue(_ sender:Any?){active?.copyValue()}
    @objc func copyPath(_ sender:Any?){active?.copyPath()}
    @objc func showAbout(_ sender:Any?){NSApp.orderFrontStandardAboutPanel(options:[.applicationName:"JSONScope",.applicationVersion:"0.3.0",.credits:NSAttributedString(string:"本地 JSON 阅读器\n原树展开 JSON 字符串 · 图片 / HTML / Markdown / 公式预览\n支持编辑、撤销和保存；关闭窗口即释放文档。")])}
    func installMenus(){
        let main=NSMenu();NSApp.mainMenu=main
        func submenu(_ title:String)->NSMenu{let item=NSMenuItem();main.addItem(item);let sub=NSMenu(title:title);item.submenu=sub;return sub}
        func add(_ menu:NSMenu,_ title:String,_ sel:Selector,_ key:String="",_ flags:NSEvent.ModifierFlags = .command,_ target:AnyObject?=nil){let i=NSMenuItem(title:title,action:sel,keyEquivalent:key);i.keyEquivalentModifierMask=flags;i.target=target;menu.addItem(i)}
        let app=submenu("JSONScope");add(app,"关于 JSONScope",#selector(showAbout),"",.command,self);app.addItem(.separator());add(app,"隐藏 JSONScope",#selector(NSApplication.hide(_:)),"h");app.addItem(.separator());add(app,"退出 JSONScope",#selector(NSApplication.terminate(_:)),"q")
        let file=submenu("文件");add(file,"新建窗口",#selector(newWindow),"n",.command,self);add(file,"打开…",#selector(openPanel),"o",.command,self);add(file,"从剪贴板打开 JSON",#selector(pasteJSON),"",.command,self);add(file,"输入 JSON…",#selector(inputJSON),"n",[.command,.shift],self);file.addItem(.separator());add(file,"保存",#selector(save),"s",.command,self);add(file,"另存为…",#selector(saveAs),"s",[.command,.shift],self);add(file,"导出当前节点…",#selector(export),"s",[.command,.option],self);add(file,"关闭窗口",#selector(NSWindow.performClose(_:)),"w")
        let edit=submenu("编辑");add(edit,"撤销",#selector(undoAction),"z",.command,self);add(edit,"重做",#selector(redoAction),"z",[.command,.shift],self);add(edit,"编辑原始值",#selector(editNode),"e",.command,self);add(edit,"应用节点草稿",#selector(applyDraft),"\r",.command,self);edit.addItem(.separator());add(edit,"复制",#selector(copyAction),"c",.command,self);add(edit,"粘贴",#selector(pasteAction),"v",.command,self);add(edit,"剪切",#selector(NSText.cut(_:)),"x");add(edit,"全选",#selector(NSText.selectAll(_:)),"a");edit.addItem(.separator());add(edit,"复制选中节点的值",#selector(copyValue),"c",[.command,.shift],self);add(edit,"复制完整路径",#selector(copyPath),"c",[.command,.option],self);add(edit,"查找字段或值",#selector(find),"f",.command,self)
        let view=submenu("显示");add(view,"显示 / 隐藏结构树",#selector(toggleTree),"",.command,self);add(view,"展开 / 收起全部",#selector(expandTree),"",.command,self);add(view,"切换紧凑 / 舒适行距",#selector(toggleDensity),"",.command,self);add(view,"放大预览",#selector(quickLook),"y",.command,self)
        let navigate=submenu("前往");add(navigate,"后退",#selector(goBack),"[",.command,self);add(navigate,"前进",#selector(goForward),"]",.command,self)
        let win=submenu("窗口");add(win,"最小化",#selector(NSWindow.performMiniaturize(_:)),"m");add(win,"缩放",#selector(NSWindow.performZoom(_:)));NSApp.windowsMenu=win
    }
}

@main enum JSONScopeMain {
    static func main(){
        if CommandLine.arguments.contains("--self-test") {runSelfTests();return}
        let app=NSApplication.shared;let delegate=AppDelegate();app.delegate=delegate
        withExtendedLifetime(delegate){app.run()}
    }
}
