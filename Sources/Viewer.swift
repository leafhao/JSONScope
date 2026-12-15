import AppKit
import WebKit
import UniformTypeIdentifiers

final class ViewerController:NSWindowController,NSOutlineViewDataSource,NSOutlineViewDelegate,NSSearchFieldDelegate,NSTextViewDelegate,WKNavigationDelegate,NSMenuDelegate,NSSplitViewDelegate,NSWindowDelegate,NSToolbarDelegate {
    var jsonDocument:JSONDocument?,root:JSONNode?,currentNode:JSONNode?,sourceURL:URL?
    var revision=UUID(),savedRevision:UUID?,sourceDigest:Data?
    var undoEdits:[EditRecord]=[],redoEdits:[EditRecord]=[]
    var drafts:[NodeIdentity:NodeDraft]=[:]
    var loadGeneration=0,searchGeneration=0,previewGeneration=0,editGeneration=0,overviewGeneration=0
    var searchTask:DispatchWorkItem?,validationTask:DispatchWorkItem?
    var isWorking=false,allowClose=false,isLoading=false,suppressSelection=false,programmaticExpansion=false,programmaticText=false
    var pendingSaves:[()->Void]=[]
    var expandedIDs=Set<NodeIdentity>(),manuallyCollapsed=Set<NodeIdentity>()
    var autoExpansion=true,overviewComplete=false
    var preparingOverviewGeneration:Int?
    var visibleExpansionTask:DispatchWorkItem?
    var filteredChildren: [ObjectIdentifier: [JSONNode]] = [:]
    var projection:SearchProjection? { didSet { filteredChildren.removeAll() } }
    var searchSnapshot:(Set<NodeIdentity>,NSPoint,NodeIdentity?)?
    var searchBranch:[NodeStep]?,searchQuery=""
    var history:[NodeIdentity]=[],historyIndex = -1,navigatingHistory=false
    var restoringEditor=false,rawPreviewTruncated=false
    var formatOverrides:[NodeIdentity:ContentMode]=[:]
    var nodeScrolls:[NodeIdentity:NSPoint]=[:]
    var quickPreview:QuickPreview?
    var currentImageURL:URL?,imageZoom=100
    var currentResourceURL:URL?,remoteRequest:RemoteResourceLoader?,remoteJSON:Data?,remoteName="",resourceLoading=false
    var resourceRequestID=UUID()
    var onOpenData:((Data,String)->Void)?
    var webLoading=false,webReady=false,pendingPayload:[String:String]?,previewText="",previewMode:ContentMode = .text,previewNotice=""
    var onOpenFiles:(([URL])->Void)?,onPaste:(()->Void)?,onRepair:((String)->Void)?
    let outline=ScopeOutline(),treeScroll=NSScrollView(),search=NSSearchField()
    let split=NSSplitView(frame:NSRect(x:0,y:0,width:1360,height:720))
    let left=NSView(frame:NSRect(x:0,y:0,width:585,height:720)),right=ScopeBackgroundView(frame:NSRect(x:586,y:0,width:774,height:720))
    let web:WKWebView
    let rawScroll=NSScrollView(),rawText=RawValueTextView()
    var previewWork: Operation?
    let previewQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInitiated
        return queue
    }()
    var expandTextButton: NSButton!
    var previewHighlight = false
    let tabs=NSSegmentedControl(labels:["内容","原始值"],trackingMode:.selectOne,target:nil,action:nil)
    let modes=NSPopUpButton(),editModes=NSPopUpButton(),pathButton=NSPopUpButton(frame:.zero,pullsDown:true)
    let status=NSTextField(labelWithString:"⌘V 粘贴 JSON · 本地处理"),details=NSTextField(labelWithString:""),fileInfo=NSTextField(labelWithString:"")
    let titleLabel=NSTextField(labelWithString:"JSONScope")
    let spinner=NSProgressIndicator(),welcome=NSStackView(),crumbs=NSStackView(),breadcrumbBar=NSStackView()
    let editBar=NSStackView(),editFooter=NSStackView(),imageTools=NSStackView(),resourceTools=NSStackView(),searchTools=NSStackView()
    var loadResourceButton:NSButton!,openResourceJSONButton:NSButton!
    let errorLabel=NSTextField(wrappingLabelWithString:""),editHint=NSTextField(labelWithString:"")
    let searchCount=NSTextField(labelWithString:""),searchScope=NSPopUpButton()
    var saveButton:NSButton!,editButton:NSButton!,applyButton:NSButton!,draftButton:NSButton!,undoButton:NSButton!,redoButton:NSButton!,expandButton:NSButton!,backButton:NSButton!,forwardButton:NSButton!,pathCopyButton:NSButton!
    var didSetInitialSplit=false,treeHidden=false,savedTreeFraction:CGFloat=0.43
    var inputSheet:TextSheet?
    var quickLookGeneration=0
    var searchToolsHeight:NSLayoutConstraint?
    var breadcrumbAddresses:[[NodeStep]]=[]
    var validatingDrafts=Set<NodeIdentity>()
    var validationTasks:[NodeIdentity:DispatchWorkItem]=[:]
    var searchCancellation:WorkCancellation?
    init(){
        let config=WKWebViewConfiguration();config.websiteDataStore = .nonPersistent();web=WKWebView(frame:.zero,configuration:config)
        let w=NSWindow(contentRect:NSRect(x:0,y:0,width:1360,height:850),styleMask:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView],backing:.buffered,defer:false)
        w.minSize=NSSize(width:940,height:580);w.title="JSONScope";w.titlebarAppearsTransparent=true;w.toolbarStyle = .unifiedCompact
        w.tabbingMode = .preferred;w.tabbingIdentifier="JSONScopeDocuments";w.isReleasedWhenClosed=false
        super.init(window:w);w.delegate=self;w.center();buildUI();updateDocumentState();w.initialFirstResponder=outline;w.makeFirstResponder(outline);web.navigationDelegate=self
    }
    required init?(coder:NSCoder){fatalError()}
    func button(_ title:String,_ symbol:String,_ action:Selector)->NSButton {
        let b=NSButton(title:title,target:self,action:action);b.bezelStyle = .rounded;b.controlSize = .small
        b.image=NSImage(systemSymbolName:symbol,accessibilityDescription:nil);b.imagePosition = title.isEmpty ? .imageOnly:.imageLeading;return b
    }
    @objc func openFile(){guard let window,window.attachedSheet==nil else{return};let p=NSOpenPanel();p.allowedContentTypes=[.json,.plainText,.data];p.allowsMultipleSelection=true;p.beginSheetModal(for:window){[weak self] r in if r == .OK{let urls=p.urls;DispatchQueue.main.async{self?.onOpenFiles?(urls)}}}}
    @objc func pasteJSON(){onPaste?()}
    func load(url:URL){sourceURL=url;window?.representedURL=url;load(name:url.lastPathComponent){try Data(contentsOf:url,options:.mappedIfSafe)}}
    func load(data:Data,name:String){sourceURL=nil;load(name:name){data}}
    func load(name:String,read:@escaping()throws->Data){
        loadGeneration += 1;let generation=loadGeneration;searchGeneration += 1;previewGeneration += 1;overviewGeneration += 1
        searchTask?.cancel();isLoading=true;titleLabel.stringValue=name;window?.title=name+" — JSONScope";status.stringValue="正在读取 JSON…";spinner.startAnimation(nil)
        welcome.isHidden=true;split.isHidden=false;breadcrumbBar.isHidden=false
        DispatchQueue.global(qos:.userInitiated).async{[weak self] in
            let result=Result{()->(JSONDocument,PreparedTree,Data) in
                let bytes=try read(),d=try JSONDocument.open(data:bytes,name:name);d.prepareLargeEmbedded();let r=JSONNode(d,0,address:[])
                let plan=PreparedTree.initial(r)
                return (d,plan,DocumentFileStore.digest(bytes))
            }
            DispatchQueue.main.async{guard let self,self.loadGeneration==generation else{return};self.isLoading=false;self.spinner.stopAnimation(nil)
                switch result {
                case .success(let (doc,plan,digest)):
                    self.jsonDocument=doc;self.root=plan.root;self.currentNode=nil;self.expandedIDs=plan.expansions;self.overviewComplete=plan.complete;self.manuallyCollapsed=[];self.autoExpansion=true
                    self.revision=UUID();self.savedRevision=self.sourceURL==nil ? nil:self.revision;self.sourceDigest=self.sourceURL==nil ? nil:digest
                    self.drafts=[:];self.undoEdits=[];self.redoEdits=[];self.history=[];self.historyIndex = -1;self.projection=nil;self.searchSnapshot=nil;self.search.stringValue="";self.searchQuery="";self.showSearchTools(false)
                    self.reloadTree(preservingSelection:nil,scroll:.zero);self.selectNode(plan.root,addHistory:true,reveal:false);self.updateDocumentState();self.status.stringValue="选中即预览 · 原始值双击编辑 · ⌘S 保存"
                    self.window?.makeFirstResponder(self.outline);self.scheduleVisibleExpansion()
                case .failure(let error):
                    self.status.stringValue=error.localizedDescription
                    if self.sourceURL==nil,let data=try? read(),let text=String(data:data,encoding:.utf8){self.onRepair?(text)}
                    else{self.rawText.isEditable=false;self.setRawText("无法解析 JSON\n\n"+error.localizedDescription)}
                }
            }
        }
    }
    func setPayload(_ payload:[String:String]){
        if !webLoading && !webReady {
            guard payload["text"] != "",let url=Bundle.main.url(forResource:"index",withExtension:"html",subdirectory:"Preview") else{return}
            webLoading=true
            web.loadFileURL(url,allowingReadAccessTo:url.deletingLastPathComponent())
        }
        pendingPayload=payload
        flushPayload()
    }
    func flushPayload(){
        guard webReady,let payload=pendingPayload else{return}
        pendingPayload=nil
        let generation=previewGeneration
        web.callAsyncJavaScript("return window.renderPayload(payload)",arguments:["payload":payload],in:nil,in:.page){[weak self] result in
            guard let self,self.previewGeneration==generation else{return}
            if case .failure(let error)=result{self.status.stringValue="预览错误："+error.localizedDescription}
        }
    }
    func webView(_ webView:WKWebView,didFinish navigation:WKNavigation!){webLoading=false;webReady=true;flushPayload()}
    func webViewWebContentProcessDidTerminate(_ webView:WKWebView){
        webReady=false;webLoading=false
        if !web.isHidden {
            setRawText("预览已中断，重新选择字段可再次加载。")
        }
    }
    func webView(_ webView:WKWebView,decidePolicyFor action:WKNavigationAction,decisionHandler:@escaping(WKNavigationActionPolicy)->Void){
        if action.navigationType == .linkActivated {if let u=action.request.url,["http","https"].contains(u.scheme ?? ""){NSWorkspace.shared.open(u)};decisionHandler(.cancel);return}
        decisionHandler(action.request.url?.isFileURL==true || action.request.url?.absoluteString=="about:blank" ? .allow:.cancel)
    }
    func showNode(_ node:JSONNode){
        previewWork?.cancel();expandTextButton.isHidden=true
        remoteRequest?.cancel();remoteRequest=nil;remoteJSON=nil;currentResourceURL=nil;resourceLoading=false;resourceTools.isHidden=true
        previewGeneration += 1;let generation=previewGeneration;refreshBreadcrumbs();refreshPathMenu()
        previewText="";previewMode = .text;currentImageURL=nil;imageTools.isHidden=true;rawText.canBeginEdit=false;rawText.isEditable=false;editBar.isHidden=true;editFooter.isHidden=true;errorLabel.isHidden=true
        if drafts[node.identity] != nil {displayDraft(node);return}
        details.stringValue=node.compactType;tabs.isEnabled=node.groupStart==nil;modes.isHidden=tabs.selectedSegment==1 || !node.isString
        let override=formatOverrides[node.identity] ?? .auto;modes.selectItem(withTitle:override.rawValue)
        let raw=tabs.selectedSegment==1 && node.groupStart==nil
        web.isHidden=true;rawScroll.isHidden=true
        status.stringValue=raw ? "原始值 · 双击正文直接编辑":"选中即预览 · 原始值双击编辑"
        // Fast selections finish before a progress message would be useful.
        DispatchQueue.main.asyncAfter(deadline:.now()+0.15){[weak self] in
            guard let self,self.previewGeneration==generation,self.rawScroll.isHidden,self.web.isHidden else{return}
            self.setRawText("正在准备内容…")
        }
        let work=BlockOperation()
        work.addExecutionBlock{[weak self,weak work] in
            guard work?.isCancelled==false else{return}
            let linesRoot=node.document.format == .jsonLines && node.index==0 && node.groupStart==nil
            let fileBytes=raw && linesRoot ? try? node.document.fileData():nil
            let limit=1_500_000,length=fileBytes?.count ?? Int(node.token.end-node.token.start),truncated=length>limit
            let needsSource=raw || (node.groupStart==nil && !node.isString)
            let source=needsSource ? (fileBytes.map{String(decoding:$0.prefix(limit),as:UTF8.self)} ?? node.document.raw(node.index,limit:limit)):""
            var text=source,mode:ContentMode = .text,notice=""
            if needsSource && !truncated && !(raw && linesRoot) {
                text=prettyJSON(source,outputLimit:limit+1)
            }
            guard work?.isCancelled==false else{return}
            if raw,linesRoot{text=source;notice="JSONL 原文 · 展开左侧记录后可逐条编辑"}
            if truncated{notice="预览已截断；复制或导出可获取完整值。";text += "\n\n…"}
            if !raw {
                if node.groupStart != nil {
                    text=node.label+" · "+node.summary;notice=""
                }else if let inner=node.embedded {
                    let big=inner.data.count>limit;text=big ? inner.raw(0,limit:limit):prettyJSON(inner.raw(0),outputLimit:limit+1);notice=big ? "JSON 字符串预览已截断。":"已解析字符串内容 · 保存时仍保持 String"
                }else if node.isString {
                    let base64Candidate=Base64Image.candidate(node.document.stringPrefix(node.index,limit:128))
                    if truncated,(base64Candidate || override == .image),length<=140_000_000,let image=Base64Image.dataURL(node.decodedValue()){text=image;mode = .image;notice="Base64 图片 · 本地解码"}
                    else if truncated{text=node.document.stringPrefix(node.index,limit:limit);notice="长字符串预览已截断。"}
                    else{
                        text=node.decodedValue()
                        if (override == .image || (override == .auto && Base64Image.candidate(String(text.prefix(128))))),let image=Base64Image.dataURL(text){
                            text=image;mode = .image;notice="Base64 图片 · 本地解码"
                        }else{mode=override == .auto ? detectedMode(text,checkBase64:false):override}
                    }
                }
            }
            if mode == .text,text.utf8.count>limit {text=String(decoding:text.utf8.prefix(limit),as:UTF8.self)+"\n\n…";notice="预览已截断；双击编辑会加载完整原始值。"}
            guard work?.isCancelled==false else{return}
            DispatchQueue.main.async{guard let self,self.previewGeneration==generation,self.currentNode?.identity==node.identity,self.drafts[node.identity]==nil else{return}
                self.previewText=text;self.previewMode=mode;self.previewNotice=notice;self.rawPreviewTruncated=truncated;self.rawText.canBeginEdit=raw && node.groupStart==nil && !linesRoot && !self.isWorking
                self.details.stringValue=node.compactType+" · "+ByteCountFormatter.string(fromByteCount:Int64(length),countStyle:.file)+(raw ? " · 双击编辑":"")
                if raw || mode == .text || mode == .url {
                    self.showTextPreview(text,highlight:raw || node.embedded != nil || !node.isString)
                    self.setPayload(["mode":"text","text":""])
                }
                else{self.web.isHidden=false;self.rawScroll.isHidden=true;self.setPayload(["mode":mode == .image ? "image":mode.rawValue.lowercased(),"text":text,"notice":notice])}
                if mode == .image{self.currentImageURL=text.hasPrefix("data:") ? nil:URL(string:text);self.imageTools.isHidden=false;self.imageZoom=100}
                if !raw,mode == .url,let url=webResourceURL(text){self.currentResourceURL=url;self.resourceTools.isHidden=false;self.loadResourceButton.title="加载内容";self.loadResourceButton.isEnabled=true;self.openResourceJSONButton.isHidden=true;self.details.stringValue="URL · "+(url.pathExtension.isEmpty ? "类型待识别":url.pathExtension.uppercased())+" · 加载后按实际内容展示"}
                if !notice.isEmpty{self.status.stringValue=notice}
                self.restoreRawScroll(node.identity);self.updateDocumentState()
            }
        }
        previewWork=work
        previewQueue.addOperation(work)
    }
    private static let previewByteLimit = 24_576

    // Keep long paragraphs out of TextKit layout until explicitly requested.
    func showTextPreview(_ text:String,highlight:Bool){
        previewHighlight=highlight
        let prefixBytes=Self.previewByteLimit/2
        guard text.utf8.count>Self.previewByteLimit else{
            expandTextButton.isHidden=true
            setRawText(text,highlight:highlight)
            return
        }
        var end=text.utf8.index(text.utf8.startIndex,offsetBy:prefixBytes)
        while end>text.utf8.startIndex && text.utf8[end] & 0xc0 == 0x80 {end=text.utf8.index(before:end)}
        setRawText(String(decoding:text.utf8[..<end],as:UTF8.self),highlight:highlight)
        expandTextButton.isHidden=false
    }
    @objc func expandTextPreview(){
        expandTextButton.isHidden=true
        setRawText(previewText,highlight:previewHighlight)
        if let node=currentNode{restoreRawScroll(node.identity)}
    }
    func setRawText(_ value:String,highlight:Bool=false){
        // TextKit can retain the previous pixels if we replace text while its
        // scroll view is hidden, especially when both values fit on one line.
        web.isHidden=true
        rawScroll.isHidden=false
        programmaticText=true
        defer {programmaticText=false}
        // Filling gaps from the previous value can keep TextKit re-laying out
        // the same lines. Only use lazy layout for large expanded text or edits.
        let lazyLayout=value.utf8.count>Self.previewByteLimit
        if let manager=rawText.layoutManager,manager.allowsNonContiguousLayout != lazyLayout {
            rawText.string=""
            manager.allowsNonContiguousLayout=lazyLayout
        }
        rawText.string=value
        rawText.undoManager?.removeAllActions()
        rawText.textColor = ScopeTheme.text
        if highlight {colorJSON(value)}
        rawText.setNeedsDisplay(rawScroll.documentVisibleRect,avoidAdditionalLayout:true)
    }
    func colorJSON(_ value:String){
        // Dense values can have tens of thousands of attribute runs. Large explicit
        // previews and editors use plain text to keep typing and selection responsive.
        guard value.utf8.count<=Self.previewByteLimit,let storage=rawText.textStorage else{return};let units=Array(value.utf16)
        let old=programmaticText;programmaticText=true
        let undo=rawText.undoManager,registration=undo?.isUndoRegistrationEnabled==true
        if registration{undo?.disableUndoRegistration()}
        defer{if registration{undo?.enableUndoRegistration()};programmaticText=old}
        storage.beginEditing();storage.addAttributes([.foregroundColor:NSColor.labelColor,.font:NSFont.monospacedSystemFont(ofSize:13,weight:.regular)],range:NSRange(location:0,length:units.count))
        let pattern="\"(?:\\\\.|[^\"\\\\])*\"|-?[0-9]+(?:\\.[0-9]+)?(?:[eE][+-]?[0-9]+)?|\\b(?:true|false|null)\\b"
        if let regex=try? NSRegularExpression(pattern:pattern){
            for match in regex.matches(in:value,range:NSRange(location:0,length:units.count)) {
                var p=NSMaxRange(match.range)
                while p<units.count && [UInt16(32),9,10,13].contains(units[p]){p += 1}
                let key=p<units.count && units[p]==58
                let color:NSColor=key ? ScopeTheme.text:units[match.range.location]==34 ? ScopeTheme.green:ScopeTheme.blue
                storage.addAttribute(.foregroundColor,value:color,range:match.range)
            }
        }
        storage.endEditing()
    }
    func saveCurrentScroll(){
        if let n=currentNode,let d=drafts[n.identity]{var copy=d;if rawText.isEditable,rawText.string != copy.text{copy.text=rawText.string;copy.version += 1;copy.error=nil};copy.selection=rawText.selectedRange();copy.scroll=rawScroll.contentView.bounds.origin;drafts[n.identity]=copy}
        else if let n=currentNode,!rawScroll.isHidden{nodeScrolls[n.identity]=rawScroll.contentView.bounds.origin}
    }
    func restoreRawScroll(_ id:NodeIdentity){rawScroll.contentView.scroll(to:nodeScrolls[id] ?? .zero);rawScroll.reflectScrolledClipView(rawScroll.contentView)}
    @objc func changePreview(){
        saveCurrentScroll();if let n=currentNode,drafts[n.identity] != nil {tabs.selectedSegment=1;status.stringValue="编辑草稿已保留；应用或取消后切换内容视图";return}
        if let n=currentNode{showNode(n)}
    }
    @objc func changeContentMode(){guard let n=currentNode else{return};formatOverrides[n.identity]=ContentMode.allCases[modes.indexOfSelectedItem];showNode(n)}
    @objc func openImage(){if let currentImageURL,["http","https"].contains(currentImageURL.scheme ?? ""){NSWorkspace.shared.open(currentImageURL)}else{status.stringValue="内嵌图片已在本地显示，可复制原始值保留完整数据"}}
    @objc func retryImage(){if currentResourceURL != nil{loadResource()}else if let n=currentNode{showNode(n)}}
    @objc func zoomIn(){imageZoom=min(300,imageZoom+25);web.evaluateJavaScript("window.setImageZoom(\(imageZoom))")}
    @objc func zoomOut(){imageZoom=max(25,imageZoom-25);web.evaluateJavaScript("window.setImageZoom(\(imageZoom))")}
    @objc func zoomFit(){imageZoom=100;web.evaluateJavaScript("window.setImageZoom('fit')")}
    @objc func showQuickPreview(){
        guard let n=currentNode else{return}
        if let p=quickPreview,p.window?.isVisible==true{p.close();return}
        guard !web.isHidden || !rawScroll.isHidden else{return}
        let text:String,mode:String
        if tabs.selectedSegment==1 || previewMode == .text || previewMode == .url{text=expandTextButton.isHidden ? rawText.string:previewText;mode="text"}else{text=previewText;mode=previewMode == .image ? "image":previewMode.rawValue.lowercased()}
        let p=QuickPreview(title:n.label,payload:["mode":mode,"text":text]);quickPreview=p;p.showWindow(nil);p.window?.makeKeyAndOrderFront(nil)
    }
    func copy(_ text:String){NSPasteboard.general.clearContents();NSPasteboard.general.setString(text,forType:.string);status.stringValue="已复制 · \(text.utf8.count.formatted()) 字节"}
    @objc func copyKey(){if let n=currentNode{copy(n.label)}}
    @objc func copyValue(){if let n=currentNode,n.groupStart==nil{copy(n.decodedValue())}}
    @objc func copyRaw(){if let n=currentNode,n.groupStart==nil{copy(n.rawValue())}}
    @objc func copyParsed(){if let n=currentNode,n.groupStart==nil{copy(n.parsedValue())}}
    @objc func exportNode(){
        guard let n=currentNode,n.groupStart==nil,let window,!isWorking else{return}
        let p=NSSavePanel();p.allowedContentTypes=[.json];p.nameFieldStringValue="node.json"
        p.beginSheetModal(for:window){[weak self] r in guard r == .OK,let url=p.url else{return};let t=n.token
            DispatchQueue.global(qos:.userInitiated).async{do{try n.document.data[Int(t.start)..<Int(t.end)].write(to:url,options:.atomic);DispatchQueue.main.async{self?.status.stringValue="已导出 · "+url.lastPathComponent}}catch{DispatchQueue.main.async{self?.showError(error)}}}
        }
    }
    func showError(_ error:Error){if let window{NSAlert(error:error).beginSheetModal(for:window)}}
    func finishedWork(){isWorking=false;spinner.stopAnimation(nil);updateDocumentState();let tasks=pendingSaves;pendingSaves=[];for task in tasks{DispatchQueue.main.async(execute:task)}}
}
