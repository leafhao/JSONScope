import AppKit

extension ViewerController {
    func childrenForView(_ node:JSONNode)->[JSONNode]{
        guard let projection else{return node.children()}
        let id=ObjectIdentifier(node)
        if let cached=filteredChildren[id]{return cached}
        let visible=node.children().filter{projection.allows($0)}
        filteredChildren[id]=visible
        return visible
    }
    func outlineView(_ view:NSOutlineView,numberOfChildrenOfItem item:Any?)->Int{if let n=item as? JSONNode{return childrenForView(n).count};return root==nil ? 0:1}
    func outlineView(_ view:NSOutlineView,child index:Int,ofItem item:Any?)->Any{if let n=item as? JSONNode{return childrenForView(n)[index]};return root!}
    func outlineView(_ view:NSOutlineView,isItemExpandable item:Any)->Bool{guard let n=item as? JSONNode else{return false};return projection == nil ? n.expandable:!childrenForView(n).isEmpty}
    func outlineView(_ view:NSOutlineView,rowViewForItem item:Any)->NSTableRowView?{SourceRow()}
    func outlineView(_ view:NSOutlineView,viewFor tableColumn:NSTableColumn?,item:Any)->NSView?{
        guard let n=item as? JSONNode else{return nil};let id=NSUserInterfaceItemIdentifier("node")
        let row=(view.makeView(withIdentifier:id,owner:self) as? TreeRow) ?? TreeRow(frame:.zero);row.identifier=id
        configureTreeRow(row,for:n)
        return row
    }
    private func configureTreeRow(_ row:TreeRow,for node:JSONNode){
        let draft=drafts[node.identity]
        row.configure(node,expanded:outline.isItemExpanded(node),query:searchQuery,draftError:draft?.error != nil,hasDraft:draft != nil)
    }
    private func refreshTreeRow(_ node:JSONNode){
        let row=outline.row(forItem:node)
        guard row>=0,let cell=outline.view(atColumn:0,row:row,makeIfNecessary:false) as? TreeRow else{return}
        configureTreeRow(cell,for:node)
    }
    func outlineViewSelectionDidChange(_ notification:Notification){
        guard !suppressSelection,outline.selectedRow>=0,let next=outline.item(atRow:outline.selectedRow) as? JSONNode else{return}
        guard next !== currentNode else{return}
        let old=currentNode?.identity;saveCurrentScroll();currentNode=next;showNode(next);updateDocumentState();addHistory(next.identity)
        if let old,old != next.identity,let draft=drafts[old],!isWorking{applyDrafts([draft],jumpOnError:false){_ in}}
    }
    func outlineViewItemDidExpand(_ notification:Notification){
        guard let n=notification.userInfo?["NSObject"] as? JSONNode else{return}
        expandedIDs.insert(n.identity)
        if !programmaticExpansion{
            manuallyCollapsed.remove(n.identity)
            refreshTreeRow(n)
            scheduleVisibleExpansion()
        }
    }
    func outlineViewItemDidCollapse(_ notification:Notification){
        guard let n=notification.userInfo?["NSObject"] as? JSONNode else{return}
        expandedIDs.remove(n.identity)
        if !programmaticExpansion{
            manuallyCollapsed.insert(n.identity)
            visibleExpansionTask?.cancel()
            overviewGeneration += 1
            refreshTreeRow(n)
        }
    }
    func canonicalNode(_ identity:NodeIdentity,nearest:Bool=false,reveal:Bool=false)->JSONNode?{
        guard var n=root else{return nil}
        for step in identity.address {
            guard case let .member(ordinal,key)=step else{continue}
            var children=n.children()
            if reveal{outline.expandItem(n);expandedIDs.insert(n.identity)}
            if let group=children.first(where:{$0.groupStart != nil && ordinal >= $0.groupOrdinal && ordinal<$0.groupOrdinal+$0.groupCount}) {
                if reveal{outline.expandItem(group);expandedIDs.insert(group.identity)}
                children=group.children()
                let offset=ordinal-group.groupOrdinal
                guard offset<children.count else{return nearest ? n:nil}
                let child=children[offset]
                guard key==nil || child.label==key else{return nearest ? n:nil};n=child
            }else{
                guard ordinal<children.count else{return nearest ? n:nil}
                let child=children[ordinal]
                guard key==nil || child.label==key else{return nearest ? n:nil};n=child
            }
        }
        if let ordinal=identity.groupOrdinal {
            if let group=n.children().first(where:{$0.groupStart != nil && $0.groupOrdinal==ordinal}){return group}
            return nearest ? n:nil
        }
        return nearest || n.identity==identity ? n:nil
    }
    func reloadTree(preservingSelection identity:NodeIdentity?,scroll:NSPoint?=nil){
        guard let root else{return};suppressSelection=true;programmaticExpansion=true
        outline.reloadData()
        outline.beginUpdates()
        func expand(_ node:JSONNode){
            let force=projection?.ancestors.contains(node.address)==true
            guard (expandedIDs.contains(node.identity) || force),(!manuallyCollapsed.contains(node.identity) || projection != nil),node.expandable else{return}
            outline.expandItem(node)
            for child in childrenForView(node){expand(child)}
        }
        if projection==nil,autoExpansion,manuallyCollapsed.isEmpty,overviewComplete {outline.expandItem(root,expandChildren:true)}else{expand(root)}
        outline.endUpdates()
        if let identity,let n=canonicalNode(identity,nearest:true),outline.row(forItem:n)>=0{outline.selectRowIndexes(IndexSet(integer:outline.row(forItem:n)),byExtendingSelection:false);currentNode=n}
        let visible=outline.rows(in:treeScroll.contentView.bounds)
        if visible.location != NSNotFound,visible.length>0 {outline.reloadData(forRowIndexes:IndexSet(integersIn:visible.location..<min(NSMaxRange(visible),outline.numberOfRows)),columnIndexes:IndexSet(integer:0))}
        programmaticExpansion=false;suppressSelection=false
        if let scroll{treeScroll.contentView.scroll(to:NSPoint(x:0,y:scroll.y));treeScroll.reflectScrolledClipView(treeScroll.contentView)}
    }
    func selectNode(_ node:JSONNode,addHistory:Bool,reveal:Bool=true){
        let target=node.identity
        if projection != nil && !(projection?.allows(node) ?? true){clearSearch()}
        suppressSelection=true;programmaticExpansion=true
        let n=reveal ? (canonicalNode(target,nearest:true,reveal:true) ?? node):node
        let row=outline.row(forItem:n)
        if row>=0{outline.selectRowIndexes(IndexSet(integer:row),byExtendingSelection:false);if reveal{outline.scrollRowToVisible(row)}}
        programmaticExpansion=false;suppressSelection=false
        saveCurrentScroll();currentNode=n;showNode(n);if addHistory{self.addHistory(n.identity)};updateDocumentState()
    }
    func navigate(_ identity:NodeIdentity,history:Bool=true,autoApply:Bool=true){
        guard let n=canonicalNode(identity,nearest:true) else{return}
        let old=currentNode?.identity;selectNode(n,addHistory:history)
        if autoApply,let old,old != n.identity,let draft=drafts[old],!isWorking{applyDrafts([draft],jumpOnError:false){_ in}}
    }
    func addHistory(_ identity:NodeIdentity){
        if historyIndex>=0,historyIndex<history.count,history[historyIndex]==identity{return}
        if historyIndex+1<history.count{history.removeSubrange((historyIndex+1)..<history.count)}
        history.append(identity);if history.count>100{history.removeFirst()};historyIndex=history.count-1;refreshHistoryButtons()
    }
    func refreshHistoryButtons(){backButton?.isEnabled=historyIndex>0;forwardButton?.isEnabled=historyIndex+1<history.count}
    @objc func goBack(){guard historyIndex>0 else{return};historyIndex -= 1;navigate(history[historyIndex],history:false);refreshHistoryButtons()}
    @objc func goForward(){guard historyIndex+1<history.count else{return};historyIndex += 1;navigate(history[historyIndex],history:false);refreshHistoryButtons()}
    @objc func collapseTree(){
        guard let root else{return}
        if outline.numberOfRows>1 && expandedIDs.contains(where:{$0 != root.identity}) {
            autoExpansion=false;visibleExpansionTask?.cancel();overviewGeneration += 1
            programmaticExpansion=true;suppressSelection=true
            outline.collapseItem(nil,collapseChildren:true)
            outline.expandItem(root)
            let selectedRow=currentNode.map{outline.row(forItem:$0)} ?? -1
            if selectedRow>=0 {
                outline.selectRowIndexes(IndexSet(integer:selectedRow),byExtendingSelection:false)
            }
            expandedIDs=[root.identity];programmaticExpansion=false;suppressSelection=false
            expandButton.setAccessibilityLabel("展开全部")
            let visible=outline.rows(in:treeScroll.contentView.bounds)
            if visible.location != NSNotFound {
                for row in visible.location..<min(NSMaxRange(visible),outline.numberOfRows) {
                    if let node=outline.item(atRow:row) as? JSONNode{refreshTreeRow(node)}
                }
            }
            if selectedRow<0{selectNode(root,addHistory:true,reveal:false)}
        }else{autoExpansion=true;manuallyCollapsed=[];prepareAndExpand(root,budget:8_000);expandButton.setAccessibilityLabel("收起全部")}
    }
    @objc func expandBranch(){if let n=currentNode{autoExpansion=true;manuallyCollapsed.remove(n.identity);prepareAndExpand(n,budget:8_000)}}
    func scheduleVisibleExpansion(){
        guard autoExpansion,searchQuery.isEmpty,projection==nil,!isWorking,!isLoading,!programmaticExpansion,!suppressSelection,!split.isHidden,!treeHidden,root != nil else{return}
        visibleExpansionTask?.cancel()
        let generation=overviewGeneration
        let task=DispatchWorkItem{[weak self] in
            guard let self,self.overviewGeneration==generation else{return}
            self.expandVisibleBranches()
        }
        visibleExpansionTask=task
        DispatchQueue.main.asyncAfter(deadline:.now()+0.08,execute:task)
    }
    private func expandVisibleBranches(){
        guard autoExpansion,searchQuery.isEmpty,projection==nil,!isWorking,!isLoading,preparingOverviewGeneration != overviewGeneration,!programmaticExpansion,!suppressSelection,!split.isHidden,!treeHidden else{return}
        let range=outline.rows(in:treeScroll.contentView.bounds)
        guard range.location != NSNotFound,range.length>0 else{return}
        let end=min(outline.numberOfRows,NSMaxRange(range)+12)
        var candidates:[JSONNode]=[]
        for row in range.location..<end {
            guard let n=outline.item(atRow:row) as? JSONNode,!outline.isItemExpanded(n),!manuallyCollapsed.contains(n.identity) else{continue}
            if n.expandable{candidates.append(n);if candidates.count>=6{break}}
        }
        if !candidates.isEmpty{prepareAndExpandNodes(candidates,budget:384,automatic:true)}
    }
    func prepareAndExpand(_ node:JSONNode,budget:Int){prepareAndExpandNodes([node],budget:budget)}
    func prepareAndExpandNodes(_ nodes:[JSONNode],budget:Int,automatic:Bool=false){
        guard !nodes.isEmpty,let root else{return}
        overviewGeneration += 1
        let generation=overviewGeneration
        preparingOverviewGeneration=generation
        let scrollOrigin=treeScroll.contentView.bounds.origin
        DispatchQueue.global(qos:.userInitiated).async{[weak self] in
            var expansions=Set<NodeIdentity>()
            for node in nodes{expansions.formUnion(PreparedTree(node,budget:max(64,budget/nodes.count)).expansions)}
            DispatchQueue.main.async{
                guard let self,self.root === root,self.overviewGeneration==generation else{return}
                self.preparingOverviewGeneration=nil
                guard self.autoExpansion else{return}
                if automatic {
                    guard self.projection==nil,!self.isWorking,!self.treeHidden else{return}
                    if self.treeScroll.contentView.bounds.origin != scrollOrigin {
                        self.scheduleVisibleExpansion()
                        return
                    }
                }
                self.applyPreparedExpansions(expansions,to:nodes)
            }
        }
    }
    private func applyPreparedExpansions(_ expansions:Set<NodeIdentity>,to nodes:[JSONNode]){
        // A scroll-triggered batch only changes the prepared branches that are still in the outline.
        programmaticExpansion=true;suppressSelection=true
        var changed:[JSONNode]=[]
        outline.beginUpdates()
        defer{
            outline.endUpdates()
            for node in changed{refreshTreeRow(node)}
            programmaticExpansion=false;suppressSelection=false
        }
        func expand(_ node:JSONNode){
            let identity=node.identity
            guard expansions.contains(identity),!manuallyCollapsed.contains(identity) else{return}
            if !outline.isItemExpanded(node){
                outline.expandItem(node)
                expandedIDs.insert(identity)
                changed.append(node)
            }
            for child in childrenForView(node){expand(child)}
        }
        for node in nodes where outline.row(forItem:node)>=0{expand(node)}
    }
    func showSearchTools(_ show:Bool){searchTools.isHidden = !show;searchToolsHeight?.constant=show ? 24:0}
    @objc func focusSearch(){if treeHidden{toggleTree()};window?.makeFirstResponder(search)}
    @objc func clearSearch(){search.stringValue="";controlTextDidChange(Notification(name:NSControl.textDidChangeNotification))}
    @objc func changeSearchScope(){searchBranch=searchScope.indexOfSelectedItem==1 ? currentNode?.address:nil;startSearch()}
    func controlTextDidChange(_ obj:Notification){startSearch()}
    func startSearch(){
        searchTask?.cancel();searchCancellation?.cancel();let cancellation=WorkCancellation();searchCancellation=cancellation;searchGeneration += 1;let generation=searchGeneration
        let query=search.stringValue.trimmingCharacters(in:.whitespacesAndNewlines);searchQuery=query
        guard let document=jsonDocument else{return}
        if query.isEmpty {
            projection=nil;showSearchTools(false)
            if let saved=searchSnapshot{expandedIDs=saved.0;reloadTree(preservingSelection:saved.2,scroll:saved.1);if let n=currentNode{showNode(n)}}else{reloadTree(preservingSelection:currentNode?.identity)}
            searchSnapshot=nil;searchBranch=nil;searchScope.selectItem(at:0);status.stringValue="选中即预览 · 原始值双击编辑";return
        }
        visibleExpansionTask?.cancel();overviewGeneration += 1
        if searchSnapshot==nil{searchSnapshot=(expandedIDs,treeScroll.contentView.bounds.origin,currentNode?.identity)}
        showSearchTools(true);searchCount.stringValue="正在查找…";let branch=searchBranch
        let work=DispatchWorkItem{[weak self] in
            var result=SearchProjection(),visited=0
            func scan(_ doc:JSONDocument,_ prefix:[NodeStep],_ depth:Int){
                guard depth<16 else{return}
                for i in 0..<doc.count {
                    if result.matches.count>=200{return};visited += 1
                    if visited%256==0 && cancellation.isCancelled{return}
                    let token=doc.token(i)
                    if token.parent != UInt32.max,doc.token(Int(token.parent)).kind==J_OBJECT,token.key==UInt32.max{continue}
                    let key=token.key==UInt32.max ? "":doc.string(Int(token.key))
                    let keyMatch=key.localizedCaseInsensitiveContains(query)
                    let scalar=token.kind != J_OBJECT && token.kind != J_ARRAY
                    let value=scalar ? (token.kind==J_STRING && token.end-token.start<=8_000_000 ? doc.string(i):doc.raw(i,limit:8_000_000)):""
                    let valueMatch=scalar && value.localizedCaseInsensitiveContains(query)
                    // Avoid parsing every embedded string in a large document when its text
                    // cannot match. Unicode escapes are the one case requiring a deeper scan.
                    if token.kind==J_STRING,doc.couldBeEmbedded(i),(keyMatch || valueMatch || value.contains("\\u")),let inner=doc.embeddedDocument(i) {
                        let local=prefix+doc.localSteps(i)
                        if let branch,!addressContains(branch,local),!addressContains(local,branch){continue}
                        if keyMatch,(branch==nil || addressContains(branch!,local)){result.include(local,branch:true)}
                        scan(inner,local+[.decode(inner.origin?.envelopes.count ?? 1)],depth+1);continue
                    }
                    guard keyMatch || valueMatch else{continue}
                    let local=prefix+doc.localSteps(i)
                    if let branch,!addressContains(branch,local){continue}
                    result.include(local,branch:keyMatch && !scalar)
                }
            }
            scan(document,[],0)
            DispatchQueue.main.async{guard let self,self.searchGeneration==generation,self.jsonDocument === document else{return}
                self.projection=result;self.reloadTree(preservingSelection:self.currentNode?.identity,scroll:.zero)
                if self.currentNode.map({self.outline.row(forItem:$0)<0}) ?? true {
                    let first=(0..<self.outline.numberOfRows).lazy.compactMap{self.outline.item(atRow:$0) as? JSONNode}.first{result.matches.contains($0.address)}
                    if let first{self.navigate(first.identity,history:false)}
                }
                self.searchCount.stringValue="\(result.matches.count) 个匹配\(result.matches.count>=200 ? "（前 200 项）":"")";self.status.stringValue="查找保留祖先路径 · 包含嵌套 JSON · 超长单值搜索前 8 MB"
            }
        }
        searchTask=work;DispatchQueue.global(qos:.userInitiated).asyncAfter(deadline:.now()+0.25,execute:work)
    }
    func refreshBreadcrumbs(){
        for v in crumbs.arrangedSubviews{crumbs.removeArrangedSubview(v);v.removeFromSuperview()};breadcrumbAddresses=[]
        guard let n=currentNode else{return}
        var items:[(String,[NodeStep],Bool)]=[("$",[],false)],prefix:[NodeStep]=[]
        for step in n.address {
            switch step {
            case .decode:items.append(("JSON ↳",prefix,true));prefix.append(step)
            case let .member(ordinal,key):prefix.append(step);items.append((key ?? "[\(ordinal)]",prefix,false))
            }
        }
        let visible=items.count>7 ? [items[0],("…",[],false)]+Array(items.suffix(5)):items
        for (title,address,boundary) in visible {
            let b=NSButton(title:title.isEmpty ? "\"\"":title,target:self,action:title=="…" ? #selector(allBreadcrumbs(_:)):#selector(breadcrumbClicked(_:)));b.bezelStyle = .inline;b.font = boundary ? .systemFont(ofSize:10,weight:.medium):.monospacedSystemFont(ofSize:11,weight:.regular);b.contentTintColor=boundary ? .controlAccentColor:.secondaryLabelColor;b.lineBreakMode = .byTruncatingMiddle;b.toolTip=title=="…" ? n.logicalPath:title;b.tag=breadcrumbAddresses.count;breadcrumbAddresses.append(address);b.widthAnchor.constraint(lessThanOrEqualToConstant:135).isActive=true;b.setContentCompressionResistancePriority(.defaultLow,for:.horizontal);crumbs.addArrangedSubview(b)
            if title != visible.last?.0{let sep=NSTextField(labelWithString:"›");sep.textColor = .tertiaryLabelColor;sep.font = .systemFont(ofSize:11);crumbs.addArrangedSubview(sep)}
        }
        crumbs.toolTip=n.logicalPath;refreshHistoryButtons()
    }
    @objc func breadcrumbClicked(_ sender:NSButton){guard sender.tag<breadcrumbAddresses.count else{return};navigate(NodeIdentity(address:breadcrumbAddresses[sender.tag]))}
    @objc func allBreadcrumbs(_ sender:NSButton){
        guard let n=currentNode else{return};let menu=NSMenu();var prefix:[NodeStep]=[];let root=NSMenuItem(title:"$",action:#selector(breadcrumbMenuClicked(_:)),keyEquivalent:"");root.target=self;root.representedObject=NodeIdentity(address:[]);menu.addItem(root)
        for step in n.address{prefix.append(step);if case let .member(i,key)=step{let item=NSMenuItem(title:key ?? "[\(i)]",action:#selector(breadcrumbMenuClicked(_:)),keyEquivalent:"");item.target=self;item.representedObject=NodeIdentity(address:prefix);menu.addItem(item)}}
        menu.popUp(positioning:nil,at:NSPoint(x:0,y:sender.bounds.height),in:sender)
    }
    @objc func breadcrumbMenuClicked(_ sender:NSMenuItem){if let id=sender.representedObject as? NodeIdentity{navigate(id)}}
}
