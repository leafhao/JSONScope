import AppKit

extension ViewerController {
    var hasUnsavedChanges:Bool {jsonDocument != nil && (savedRevision != revision || drafts.values.contains{$0.isChanged})}
    func updateDocumentState(){
        window?.isDocumentEdited=hasUnsavedChanges
        saveButton?.isEnabled=jsonDocument != nil && !isWorking && (hasUnsavedChanges || !drafts.isEmpty)
        let linesRoot=currentNode?.document.format == .jsonLines && currentNode?.index==0 && currentNode?.groupStart==nil
        editButton?.isEnabled=currentNode != nil && currentNode?.groupStart==nil && !linesRoot && !isWorking
        undoButton?.isEnabled = !undoEdits.isEmpty && !isWorking;redoButton?.isEnabled = !redoEdits.isEmpty && !isWorking
        let changed=drafts.values.filter{$0.isChanged},errors=changed.filter{$0.error != nil}
        draftButton?.isHidden=false;draftButton?.title=errors.isEmpty ? "\(changed.count) 处草稿":"\(errors.count) 处待修正";draftButton?.contentTintColor=errors.isEmpty ? .controlAccentColor:.systemRed
        if let item=window?.toolbar?.items.first(where:{$0.itemIdentifier.rawValue=="drafts"}){item.label=draftButton.title}
        if let toolbar=window?.toolbar {
            let index=toolbar.items.firstIndex{$0.itemIdentifier.rawValue=="drafts"}
            if changed.isEmpty,let index{toolbar.removeItem(at:index)}
            else if !changed.isEmpty,index==nil {let position=toolbar.items.firstIndex{$0.itemIdentifier.rawValue=="undo"} ?? toolbar.items.count;toolbar.insertItem(withItemIdentifier:.init("drafts"),at:position)}
        }
        if let doc=jsonDocument {fileInfo.stringValue=ByteCountFormatter.string(fromByteCount:Int64(doc.data.count),countStyle:.file);window?.subtitle=hasUnsavedChanges ? "未保存":""}
        rawText.canBeginEdit=tabs.selectedSegment==1 && currentNode?.groupStart==nil && !linesRoot && !isWorking && drafts[currentNode?.identity ?? NodeIdentity(address:[])]==nil
        pathCopyButton?.isEnabled=currentNode != nil && currentNode?.groupStart==nil
        if !editBar.isHidden,let n=currentNode,let draft=drafts[n.identity] {
            rawText.isEditable = !isWorking
            applyButton?.isEnabled=draft.error==nil && !isWorking && !validatingDrafts.contains(n.identity)
        }
        refreshHistoryButtons()
    }
    func modeText(_ n:JSONNode,_ mode:DraftMode)->String {
        switch mode {
        case .text:return n.decodedValue()
        case .parsed:if let d=n.embedded{return d.data.count<=1_500_000 ? prettyJSON(d.raw(0)):d.raw(0)};return n.rawValue()
        case .raw:return n.token.end-n.token.start<=1_500_000 ? prettyJSON(n.rawValue()):n.rawValue()
        }
    }
    @objc func editNode(){beginInlineEdit(caret:0,scroll:.zero)}
    func beginInlineEdit(caret:Int,scroll:NSPoint){
        guard let n=currentNode,n.groupStart==nil,let doc=jsonDocument,!isWorking,window?.attachedSheet==nil else{return}
        if doc.format == .jsonLines,n.index==0{status.stringValue="请展开 JSONL 记录后逐条编辑；保存仍保持逐行格式";return}
        saveCurrentScroll()
        if drafts[n.identity] != nil {displayDraft(n);window?.makeFirstResponder(rawText);return}
        let overlapping=drafts.values.filter{$0.identity != n.identity && (addressContains($0.identity.address,n.address) || addressContains(n.address,$0.identity.address))}
        if !overlapping.isEmpty {
            applyDrafts(Array(overlapping),jumpOnError:true){[weak self] success in if success{self?.beginInlineEdit(caret:caret,scroll:scroll)}};return
        }
        previewGeneration += 1;let generation=previewGeneration;isWorking=true;updateDocumentState();spinner.startAnimation(nil);status.stringValue="正在准备完整原始值…"
        DispatchQueue.global(qos:.userInitiated).async{[weak self] in
            guard let self else{return};let text=self.modeText(n,.raw);var draft=NodeDraft(node:n,text:text);draft.selection=NSRange(location:min(caret,(text as NSString).length),length:0);draft.scroll=scroll
            DispatchQueue.main.async{
                guard self.jsonDocument === doc else{self.finishedWork();return}
                self.drafts[n.identity]=draft;self.finishedWork()
                if self.currentNode?.identity==n.identity,self.previewGeneration==generation{self.displayDraft(n);self.status.stringValue="编辑原始值 · ⌘↩ 应用 · ⌘S 保存";self.window?.makeFirstResponder(self.rawText)}
                self.outline.reloadItem(n)
            }
        }
    }
    func displayDraft(_ node:JSONNode){
        guard let draft=drafts[node.identity] else{return}
        remoteRequest?.cancel();remoteRequest=nil;resourceLoading=false;resourceTools.isHidden=true;ocrTools.isHidden=true
        previewGeneration += 1;tabs.selectedSegment=1;tabs.isEnabled=true;modes.isHidden=true
        web.isHidden=true;setPayload(["mode":"text","text":""]);rawScroll.isHidden=false;imageTools.isHidden=true
        editBar.isHidden=false;editFooter.isHidden=false;errorLabel.isHidden=false
        editModes.removeAllItems();editModes.addItem(withTitle:DraftMode.raw.rawValue)
        if node.isString{editModes.addItem(withTitle:DraftMode.text.rawValue)}
        if node.embedded != nil{editModes.addItem(withTitle:DraftMode.parsed.rawValue)}
        editModes.selectItem(withTitle:draft.mode.rawValue)
        editHint.stringValue=draft.mode == .raw ? "保留引号与转义 · 可显式改变类型":draft.mode == .text ? "自动处理引号 · 保持 String":"自动逐层转义写回 · 保持 String"
        setRawText(draft.text,highlight:draft.mode != .text && draft.text.utf8.count<=1_500_000)
        rawText.isEditable = !isWorking;rawText.canBeginEdit=false
        rawText.setSelectedRange(NSRange(location:min(draft.selection.location,(draft.text as NSString).length),length:min(draft.selection.length,max(0,(draft.text as NSString).length-draft.selection.location))))
        rawScroll.contentView.scroll(to:draft.scroll);rawScroll.reflectScrolledClipView(rawScroll.contentView)
        errorLabel.stringValue=draft.error ?? "";applyButton.isEnabled=draft.error==nil && !isWorking && !validatingDrafts.contains(node.identity)
        details.stringValue=node.compactType+" · 编辑中";updateDocumentState()
    }
    func textDidChange(_ notification:Notification){
        guard !programmaticText,rawText.isEditable,let n=currentNode,var draft=drafts[n.identity] else{return}
        draft.text=rawText.string;draft.version += 1;draft.selection=rawText.selectedRange();draft.scroll=rawScroll.contentView.bounds.origin;draft.error=nil;drafts[n.identity]=draft
        updateDocumentState();outline.reloadItem(n);validateInBackground(draft)
    }
    func validateInBackground(_ draft:NodeDraft){
        validationTasks[draft.identity]?.cancel();validatingDrafts.insert(draft.identity);applyButton.isEnabled=false
        let work=DispatchWorkItem{[weak self] in
            let result=Result{try draftReplacement(draft)};let error:String?
            if case .failure(let e)=result{error=draftError(draft,e)}else{error=nil}
            DispatchQueue.main.async{guard let self,var current=self.drafts[draft.identity],current.version==draft.version,current.mode==draft.mode else{return}
                self.validatingDrafts.remove(draft.identity);current.error=error;self.drafts[draft.identity]=current
                if self.currentNode?.identity==draft.identity {
                    self.errorLabel.stringValue=error ?? "";self.applyButton.isEnabled=error==nil && !self.isWorking
                    // Syntax coloring does not replace text or reset the text undo stack.
                    if current.mode != .text,current.text.utf8.count<=1_500_000{let selection=self.rawText.selectedRange();self.colorJSON(current.text);self.rawText.setSelectedRange(selection)}
                }
                self.updateDocumentState();if let n=self.canonicalNode(draft.identity){self.outline.reloadItem(n)}
            }
        }
        validationTasks[draft.identity]=work;DispatchQueue.global(qos:.userInitiated).asyncAfter(deadline:.now()+0.25,execute:work)
    }
    @objc func changeDraftMode(){
        saveCurrentScroll();guard let n=currentNode,let doc=jsonDocument,let draft=drafts[n.identity],let title=editModes.selectedItem?.title,let mode=DraftMode(rawValue:title),mode != draft.mode,!isWorking else{return}
        saveCurrentScroll();validationTasks.removeValue(forKey:n.identity)?.cancel();validatingDrafts.remove(n.identity);isWorking=true;rawText.isEditable=false;updateDocumentState();spinner.startAnimation(nil)
        DispatchQueue.global(qos:.userInitiated).async{[weak self] in
            guard let self else{return}
            let result=Result{()->NodeDraft in
                let batch=try applyDraftBatch([draft],to:doc)
                guard let (d,i)=batch.document.locate(n.address) else{throw JSONFailure.invalid("节点已变化",0)}
                let edited=JSONNode(d,i,label:n.label,path:n.path,depth:n.embeddedDepth,address:n.address)
                var converted=draft;converted.mode=mode;converted.text=self.modeText(edited,mode);converted.initialText=self.modeText(n,mode);converted.error=nil;converted.version += 1;converted.selection=NSRange(location:0,length:0);converted.scroll = .zero;return converted
            }
            DispatchQueue.main.async{self.finishedWork();switch result {
            case .success(let converted):self.drafts[n.identity]=converted
            case .failure(let e):self.drafts[n.identity]?.error=(e as? DraftFailure)?.reason ?? draftError(draft,e)
            };if let current=self.currentNode,current.identity==n.identity{self.displayDraft(current);self.window?.makeFirstResponder(self.rawText)}}
        }
    }
    @objc func cancelDraft(){
        guard let n=currentNode,!isWorking else{return};drafts.removeValue(forKey:n.identity);validatingDrafts.remove(n.identity);validationTasks.removeValue(forKey:n.identity)?.cancel();rawText.isEditable=false;showNode(n);outline.reloadItem(n);updateDocumentState();window?.makeFirstResponder(outline)
    }
    @objc func applyCurrentDraft(){
        saveCurrentScroll();guard let id=currentNode?.identity,let draft=drafts[id] else{return};applyDrafts([draft],jumpOnError:true){[weak self] success in if success{self?.window?.makeFirstResponder(self?.outline)}}
    }
    @objc func jumpToDraft(){
        let list=drafts.values.sorted{($0.error==nil ? 1:0)<($1.error==nil ? 1:0)}
        if let d=list.first{navigate(d.identity);if let n=currentNode{displayDraft(n);window?.makeFirstResponder(rawText)}}
    }
    func applyDrafts(_ selected:[NodeDraft],jumpOnError:Bool,completion:@escaping(Bool)->Void){
        guard !isWorking,let doc=jsonDocument else{completion(false);return}
        guard !selected.isEmpty else{completion(true);return}
        isWorking=true;rawText.isEditable=false;spinner.startAnimation(nil);updateDocumentState()
        DispatchQueue.global(qos:.userInitiated).async{[weak self] in
            let result=Result{()->(DraftBatch,PreparedTree) in
                let batch=try applyDraftBatch(selected,to:doc);let root=JSONNode(batch.document,0,address:[])
                return (batch,PreparedTree(root,budget:batch.document.data.count<8_000_000 && batch.document.count<12_000 ? 12_000:2_000))
            }
            DispatchQueue.main.async{guard let self else{completion(false);return}
                switch result {
                case .failure(let e):
                    if let failed=e as? DraftFailure{self.drafts[failed.identity]?.error=failed.reason;self.validatingDrafts.remove(failed.identity)}
                    self.finishedWork()
                    if jumpOnError,let failed=e as? DraftFailure{self.navigate(failed.identity,autoApply:false)}
                    if let n=self.currentNode,self.drafts[n.identity] != nil{self.displayDraft(n);if jumpOnError{self.window?.makeFirstResponder(self.rawText)}}
                    for draft in selected {if let n=self.canonicalNode(draft.identity){self.outline.reloadItem(n)}};self.status.stringValue=(e as? DraftFailure)?.reason ?? e.localizedDescription;completion(false)
                case .success(let (batch,tree)):
                    for draft in selected {self.drafts.removeValue(forKey:draft.identity);self.validatingDrafts.remove(draft.identity)}
                    if !batch.patches.isEmpty {
                        let next=UUID();self.undoEdits.append(EditRecord(patches:batch.patches,beforeRevision:self.revision,afterRevision:next,address:selected[0].identity.address));self.redoEdits=[];self.revision=next
                        while self.undoEdits.count>1 && (self.undoEdits.count>50 || self.undoEdits.reduce(0){$0+$1.cost}>64_000_000){self.undoEdits.removeFirst()}
                        self.installTree(tree,selection:self.currentNode?.identity)
                    }else if let n=self.currentNode{self.showNode(n)}
                    self.finishedWork();self.status.stringValue="修改已应用 · ⌘S 保存 · ⌘Z 撤销";completion(true)
                }
            }
        }
    }
    func installTree(_ tree:PreparedTree,selection:NodeIdentity?){
        let scroll=treeScroll.contentView.bounds.origin
        overviewGeneration += 1;jsonDocument=tree.root.document;root=tree.root;overviewComplete=tree.complete
        if autoExpansion{expandedIDs.formUnion(tree.expansions.filter{!manuallyCollapsed.contains($0)})}
        reloadTree(preservingSelection:selection,scroll:scroll)
        if let selection,let n=canonicalNode(selection,nearest:true){currentNode=n;showNode(n)}else{currentNode=tree.root;showNode(tree.root)}
        if projection != nil{startSearch()};updateDocumentState()
    }
    @objc func undoDocument(_ sender:Any?){applyHistory(reverse:true)}
    @objc func redoDocument(_ sender:Any?){applyHistory(reverse:false)}
    func applyHistory(reverse:Bool){
        guard !isWorking,window?.attachedSheet==nil else{return}
        if !drafts.isEmpty {saveCurrentScroll();let pending=Array(drafts.values);applyDrafts(pending,jumpOnError:true){[weak self] ok in if ok{self?.applyHistory(reverse:reverse)}};return}
        guard let doc=jsonDocument,let record=(reverse ? undoEdits.last:redoEdits.last) else{return}
        isWorking=true;rawText.isEditable=false;spinner.startAnimation(nil);updateDocumentState()
        DispatchQueue.global(qos:.userInitiated).async{[weak self] in
            let result=Result{let d=try JSONDocument(data:record.applying(to:doc.data,reverse:reverse),name:doc.name,format:doc.format,originalLines:doc.originalLines,originalArray:doc.originalArray);d.prepareLargeEmbedded();return PreparedTree(JSONNode(d,0,address:[]),budget:d.data.count<8_000_000 && d.count<12_000 ? 12_000:2_000)}
            DispatchQueue.main.async{guard let self else{return};switch result {
            case .success(let tree):if reverse{self.undoEdits.removeLast();self.redoEdits.append(record);self.revision=record.beforeRevision}else{self.redoEdits.removeLast();self.undoEdits.append(record);self.revision=record.afterRevision};self.installTree(tree,selection:NodeIdentity(address:record.address));self.status.stringValue=reverse ? "已撤销修改":"已重做修改"
            case .failure(let error):self.showError(error)
            };self.finishedWork()}
        }
    }
    @objc func saveDocument(){save(as:false)}
    @objc func saveAsDocument(){save(as:true)}
    func save(as saveAs:Bool,completion:@escaping(Bool)->Void={_ in}){
        guard jsonDocument != nil,let window,window.attachedSheet==nil else{completion(false);return}
        if isWorking{pendingSaves.append{[weak self] in self?.save(as:saveAs,completion:completion)};return}
        saveCurrentScroll()
        if !drafts.isEmpty {applyDrafts(Array(drafts.values),jumpOnError:true){[weak self] ok in if ok{self?.save(as:saveAs,completion:completion)}else{completion(false)}};return}
        if !saveAs,let url=sourceURL{write(to:url,completion:completion);return}
        let p=NSSavePanel();let lines=jsonDocument?.format == .jsonLines;p.allowedContentTypes=lines ? [.plainText,.data]:[.json];p.nameFieldStringValue=sourceURL?.lastPathComponent ?? (lines ? "Untitled.jsonl":"Untitled.json")
        p.beginSheetModal(for:window){[weak self] result in guard let self,result == .OK,let url=p.url else{completion(false);return};self.write(to:url,completion:completion)}
    }
    func write(to url:URL,completion:@escaping(Bool)->Void){
        guard let doc=jsonDocument else{completion(false);return}
        isWorking=true;updateDocumentState();spinner.startAnimation(nil);status.stringValue="正在保存…"
        let capturedRevision=revision,expected=(url.standardizedFileURL==sourceURL?.standardizedFileURL) ? sourceDigest:nil
        DispatchQueue.global(qos:.userInitiated).async{[weak self] in
            let result=Result{try DocumentFileStore.write(doc.fileData(),to:url,expectedDigest:expected)}
            DispatchQueue.main.async{guard let self else{completion(false);return};switch result {
            case .success(let digest):self.sourceURL=url;self.sourceDigest=digest;self.savedRevision=capturedRevision;self.window?.representedURL=url;self.window?.title=url.lastPathComponent+" — JSONScope";self.titleLabel.stringValue=url.lastPathComponent;self.status.stringValue="已保存 · "+url.path;self.finishedWork();completion(true)
            case .failure(let error):self.finishedWork();self.showError(error);completion(false)
            }
            }
        }
    }
    func confirmUnsaved(_ completion:@escaping(Bool)->Void){
        guard !isWorking,window?.attachedSheet==nil else{completion(false);return}
        guard hasUnsavedChanges,let window else{completion(true);return}
        window.makeKeyAndOrderFront(nil);let alert=NSAlert();alert.messageText="保存对「\(titleLabel.stringValue)」的修改？";alert.informativeText="未保存的修改和草稿将在关闭后丢失。";alert.addButton(withTitle:"保存");alert.addButton(withTitle:"不保存");alert.addButton(withTitle:"取消")
        alert.beginSheetModal(for:window){[weak self] result in
            if result == .alertFirstButtonReturn {DispatchQueue.main.async{self?.save(as:false,completion:completion)}}else{completion(result == .alertSecondButtonReturn)}
        }
    }
    func windowShouldClose(_ sender:NSWindow)->Bool{
        if allowClose{return true};guard !isWorking,sender.attachedSheet==nil else{return false}
        saveCurrentScroll();if !hasUnsavedChanges{return true}
        confirmUnsaved{[weak self] accepted in if accepted{self?.allowClose=true;self?.window?.performClose(nil)}};return false
    }
    @objc func paste(_ sender:Any?){onPaste?()}
    @objc func undo(_ sender:Any?){undoDocument(sender)}
    @objc func redo(_ sender:Any?){redoDocument(sender)}
    var preferredPathFormat:Int {let value=UserDefaults.standard.object(forKey:"pathFormat") as? Int ?? 2;return (0...4).contains(value) ? value:2}
    var pathCopyTitle:String {"复制路径 · "+["JSONPath","JSON Pointer","完整路径","JavaScript","Python"][preferredPathFormat]}
    func addPathItems(to menu:NSMenu){
        let nested=currentNode?.document.origin != nil
        for (title,tag) in [(nested ? "JSONPath（当前字符串内）":"JSONPath",0),(nested ? "JSON Pointer（当前字符串内）":"JSON Pointer",1),("完整路径（标明字符串解析层）",2),("JavaScript 取值表达式",3),("Python 取值表达式",4)] {
            let item=NSMenuItem(title:title,action:#selector(copyPathFormat(_:)),keyEquivalent:"");item.target=self;item.tag=tag;item.state=tag==preferredPathFormat ? .on:.off;item.isEnabled=currentNode != nil && currentNode?.groupStart==nil;menu.addItem(item)
        }
    }
    @objc func copyPath(){copyPathValue(format:preferredPathFormat)}
    @objc func copyPathFormat(_ sender:NSMenuItem){guard (0...4).contains(sender.tag) else{return};UserDefaults.standard.set(sender.tag,forKey:"pathFormat");copyPathValue(format:sender.tag);refreshPathMenu()}
    func copyPathValue(format tag:Int){guard let n=currentNode,n.groupStart==nil else{return};let paths=NodePaths(n),values=[paths.jsonPath,paths.pointer,paths.logical,paths.javascript,paths.python];guard values.indices.contains(tag) else{return};copy(values[tag]);if tag==4{status.stringValue="已复制 Python 表达式 · data 为根变量 · 需 import json"}else if tag==3{status.stringValue="已复制 JavaScript 表达式 · data 为根变量"}else if tag==1,paths.pointer.isEmpty{status.stringValue="已复制根节点 JSON Pointer（空字符串）"}}
    func refreshPathMenu(){
        guard let menu=pathButton.menu else{return};menu.autoenablesItems=false;menu.removeAllItems();menu.addItem(withTitle:"",action:nil,keyEquivalent:"");addPathItems(to:menu)
        pathCopyButton?.title=pathCopyTitle;pathCopyButton?.setAccessibilityLabel(pathCopyTitle)
        let detail=menu.items.first{$0.action == #selector(copyPathFormat(_:)) && $0.tag==preferredPathFormat}?.title ?? "完整路径"
        pathCopyButton?.toolTip="复制\(detail) ⌥⌘C";pathButton.toolTip="当前：\(detail)；切换复制格式"
    }
    func menuNeedsUpdate(_ menu:NSMenu){
        if outline.clickedRow>=0{outline.selectRowIndexes(IndexSet(integer:outline.clickedRow),byExtendingSelection:false)}
        menu.autoenablesItems=false;menu.removeAllItems()
        for (title,action) in [("编辑原始值",#selector(editNode)),("展开此分支",#selector(expandBranch)),("复制字段名",#selector(copyKey)),("复制值（解码后）",#selector(copyValue)),("复制原始 JSON",#selector(copyRaw)),("复制解析后的 JSON",#selector(copyParsed)),("导出当前节点…",#selector(exportNode))]{let item=NSMenuItem(title:title,action:action,keyEquivalent:"");item.target=self;item.isEnabled=currentNode != nil && (action == #selector(expandBranch) || currentNode?.groupStart==nil);menu.addItem(item)}
        let path=NSMenuItem(title:pathCopyTitle,action:#selector(copyPath),keyEquivalent:"");path.target=self;path.isEnabled=currentNode != nil && currentNode?.groupStart==nil;menu.addItem(path)
    }
}
