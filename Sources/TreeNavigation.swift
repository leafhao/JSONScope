import AppKit

extension ViewerController {
    func childrenForView(_ node:JSONNode)->[JSONNode]{
        guard let projection else{return node.children()}
        let id=ObjectIdentifier(node)
        if let cached=filteredChildren[id]{return cached}
        let children=node.children()
        let visible=projection.includesSubtree(node.address) ? children:children.filter{projection.allows($0)}
        filteredChildren[id]=visible
        return visible
    }
    func outlineView(_ view:NSOutlineView,numberOfChildrenOfItem item:Any?)->Int{if let n=item as? JSONNode{return childrenForView(n).count};return root==nil ? 0:1}
    func outlineView(_ view:NSOutlineView,child index:Int,ofItem item:Any?)->Any{if let n=item as? JSONNode{return childrenForView(n)[index]};return root!}
    func outlineView(_ view:NSOutlineView,isItemExpandable item:Any)->Bool{guard let n=item as? JSONNode else{return false};return n.expandable && (projection == nil || !childrenForView(n).isEmpty)}
    func outlineView(_ view:NSOutlineView,rowViewForItem item:Any)->NSTableRowView?{
        let id=NSUserInterfaceItemIdentifier("sourceRow")
        let row=(view.makeView(withIdentifier:id,owner:self) as? SourceRow) ?? SourceRow()
        row.identifier=id
        return row
    }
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
            if reveal,!outline.isItemExpanded(n){outline.expandItem(n);expandedIDs.insert(n.identity)}
            if children.first?.groupStart != nil,let group=children.first(where:{$0.groupStart != nil && ordinal >= $0.groupOrdinal && ordinal<$0.groupOrdinal+$0.groupCount}) {
                if reveal,!outline.isItemExpanded(group){outline.expandItem(group);expandedIDs.insert(group.identity)}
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
        programmaticExpansion=false;suppressSelection=false
        if let scroll{treeScroll.contentView.scroll(to:NSPoint(x:0,y:scroll.y));treeScroll.reflectScrolledClipView(treeScroll.contentView)}
        refreshVisibleRows()
    }
    private func refreshVisibleRows(){
        let visible=outline.rows(in:treeScroll.contentView.bounds)
        guard visible.location != NSNotFound,visible.length>0 else{return}
        for row in visible.location..<min(NSMaxRange(visible),outline.numberOfRows) {
            if let node=outline.item(atRow:row) as? JSONNode {refreshTreeRow(node)}
        }
    }
    func selectNode(_ node:JSONNode,addHistory:Bool,reveal:Bool=true){
        let target=node.identity
        if projection != nil && !(projection?.allows(node) ?? true){clearSearch()}
        suppressSelection=true;programmaticExpansion=true
        let n=reveal && outline.row(forItem:node)<0 ? (canonicalNode(target,nearest:true,reveal:true) ?? node):node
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
            refreshVisibleRows()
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
            let hadResults=projection != nil
            projection=nil;showSearchTools(false)
            if hadResults,let saved=searchSnapshot {
                let previous=currentNode
                expandedIDs=saved.0
                reloadTree(preservingSelection:saved.2,scroll:saved.1)
                if let node=currentNode,node !== previous {showNode(node)}
            }else{refreshVisibleRows()}
            searchSnapshot=nil;searchBranch=nil;searchScope.selectItem(at:0);status.stringValue="选中即预览 · 原始值双击编辑";return
        }
        visibleExpansionTask?.cancel();overviewGeneration += 1
        if searchSnapshot==nil{searchSnapshot=(expandedIDs,treeScroll.contentView.bounds.origin,currentNode?.identity)}
        showSearchTools(true);searchCount.stringValue="正在查找…";let branch=searchBranch
        let work=DispatchWorkItem{[weak self] in
            let result=SearchProjection.find(query,in:document,branch:branch,cancellation:cancellation)
            guard !cancellation.isCancelled else{return}
            DispatchQueue.main.async{guard let self,self.searchGeneration==generation,self.jsonDocument === document else{return}
                self.projection=result;self.reloadTree(preservingSelection:self.currentNode?.identity,scroll:.zero)
                if self.currentNode.map({self.outline.row(forItem:$0)<0}) ?? true {
                    let first=(0..<self.outline.numberOfRows).lazy.compactMap{self.outline.item(atRow:$0) as? JSONNode}.first{result.matches.contains($0.address)}
                    if let first{self.navigate(first.identity,history:false)}
                }
                self.searchCount.stringValue="\(result.matches.count) 个匹配\(result.matches.count>=200 ? "（前 200 项）":"")";self.status.stringValue="查找保留祖先路径 · 包含嵌套 JSON · 超长单值搜索前 8 MB"
            }
        }
        searchTask=work;DispatchQueue.global(qos:.userInitiated).asyncAfter(deadline:.now()+0.15,execute:work)
    }
    func refreshBreadcrumbs(){
        guard let node=currentNode else{return}
        var items:[(title:String,address:[NodeStep],boundary:Bool)]=[("$",[],false)]
        var prefix:[NodeStep]=[]
        for step in node.address {
            switch step {
            case .decode:
                items.append(("JSON ↳",prefix,true))
                prefix.append(step)
            case let .member(ordinal,key):
                prefix.append(step)
                items.append((key ?? "[\(ordinal)]",prefix,false))
            }
        }
        let compact=items.count>7
        if compact {items=[items[0],("…",[],false)]+items.suffix(5)}
        let logicalPath=node.logicalPath
        // Neighbouring selections often change only the final segment.
        while crumbs.arrangedSubviews.count>items.count*2-1 {
            crumbs.arrangedSubviews.last?.removeFromSuperview()
        }
        for (index,item) in items.enumerated() {
            let button:NSButton
            if index*2<crumbs.arrangedSubviews.count,let existing=crumbs.arrangedSubviews[index*2] as? NSButton {
                button=existing
            }else{
                if index>0 {
                    let separator=NSTextField(labelWithString:"›")
                    separator.textColor = .tertiaryLabelColor
                    separator.font = .systemFont(ofSize:11)
                    crumbs.addArrangedSubview(separator)
                }
                button=NSButton(title:"",target:self,action:nil)
                button.bezelStyle = .inline
                button.lineBreakMode = .byTruncatingMiddle
                button.tag=index
                button.widthAnchor.constraint(lessThanOrEqualToConstant:135).isActive=true
                button.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
                crumbs.addArrangedSubview(button)
            }
            let isMenu=compact && index==1
            let title=item.title.isEmpty ? "\"\"":item.title
            if button.title != title {button.title=title}
            button.action=isMenu ? #selector(allBreadcrumbs(_:)):#selector(breadcrumbClicked(_:))
            button.font=item.boundary ? .systemFont(ofSize:10,weight:.medium):.monospacedSystemFont(ofSize:11,weight:.regular)
            button.contentTintColor=item.boundary ? .controlAccentColor:.secondaryLabelColor
            button.toolTip=isMenu ? logicalPath:item.title
        }
        breadcrumbAddresses=items.map(\.address)
        crumbs.toolTip=logicalPath
        refreshHistoryButtons()
    }
    @objc func breadcrumbClicked(_ sender:NSButton){guard sender.tag<breadcrumbAddresses.count else{return};navigate(NodeIdentity(address:breadcrumbAddresses[sender.tag]))}
    @objc func allBreadcrumbs(_ sender:NSButton){
        guard let n=currentNode else{return};let menu=NSMenu();var prefix:[NodeStep]=[];let root=NSMenuItem(title:"$",action:#selector(breadcrumbMenuClicked(_:)),keyEquivalent:"");root.target=self;root.representedObject=NodeIdentity(address:[]);menu.addItem(root)
        for step in n.address{prefix.append(step);if case let .member(i,key)=step{let item=NSMenuItem(title:key ?? "[\(i)]",action:#selector(breadcrumbMenuClicked(_:)),keyEquivalent:"");item.target=self;item.representedObject=NodeIdentity(address:prefix);menu.addItem(item)}}
        menu.popUp(positioning:nil,at:NSPoint(x:0,y:sender.bounds.height),in:sender)
    }
    @objc func breadcrumbMenuClicked(_ sender:NSMenuItem){if let id=sender.representedObject as? NodeIdentity{navigate(id)}}
}
