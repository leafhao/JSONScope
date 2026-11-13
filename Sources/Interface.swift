import AppKit

extension ViewerController {
    func buildUI(){
        guard let window else{return}
        let outer=DropView(frame:.zero);outer.onFiles={[weak self] in self?.onOpenFiles?($0)};window.contentView=outer
        let toolbar=NSToolbar(identifier:"JSONScope.Toolbar.v3");toolbar.delegate=self;toolbar.displayMode = .iconOnly;toolbar.allowsUserCustomization=false;
        saveButton=button("保存","square.and.arrow.down",#selector(saveDocument));saveButton.toolTip="应用草稿并保存 ⌘S"
        undoButton=button("","arrow.uturn.backward",#selector(undoDocument(_:)));undoButton.toolTip="撤销 ⌘Z";undoButton.setAccessibilityLabel("撤销")
        redoButton=button("","arrow.uturn.forward",#selector(redoDocument(_:)));redoButton.toolTip="重做 ⇧⌘Z";redoButton.setAccessibilityLabel("重做")
        draftButton=button("","pencil.circle",#selector(jumpToDraft));draftButton.isHidden=true
        // Toolbar asks its delegate lazily after views are initialized.
        breadcrumbBar.orientation = .horizontal;breadcrumbBar.spacing=4;breadcrumbBar.edgeInsets=NSEdgeInsets(top:4,left:10,bottom:4,right:12);breadcrumbBar.translatesAutoresizingMaskIntoConstraints=false;outer.addSubview(breadcrumbBar)
        backButton=button("","chevron.left",#selector(goBack));backButton.toolTip="后退 ⌘[";backButton.setAccessibilityLabel("后退")
        forwardButton=button("","chevron.right",#selector(goForward));forwardButton.toolTip="前进 ⌘]";forwardButton.setAccessibilityLabel("前进")
        crumbs.orientation = .horizontal;crumbs.spacing=1;crumbs.setContentHuggingPriority(.defaultLow,for:.horizontal);crumbs.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        pathCopyButton=button(pathCopyTitle,"link",#selector(copyPath));pathCopyButton.setContentCompressionResistancePriority(.required,for:.horizontal)
        pathButton.addItem(withTitle:"");pathButton.image=NSImage(systemSymbolName:"chevron.down",accessibilityDescription:"选择路径格式");pathButton.toolTip="选择路径格式";pathButton.setAccessibilityLabel("选择路径格式");pathButton.controlSize = .small
        for v in [backButton!,forwardButton!,crumbs,pathCopyButton!,pathButton]{breadcrumbBar.addArrangedSubview(v)}
        split.isVertical=true;split.dividerStyle = .thin;split.delegate=self;split.translatesAutoresizingMaskIntoConstraints=false;split.addSubview(left);split.addSubview(right);outer.addSubview(split)
        let divider=NSBox();divider.boxType = .separator;divider.translatesAutoresizingMaskIntoConstraints=false;outer.addSubview(divider)
        spinner.style = .spinning;spinner.controlSize = .small;spinner.isDisplayedWhenStopped=false
        status.font = .systemFont(ofSize:11);status.textColor = .secondaryLabelColor;status.lineBreakMode = .byTruncatingMiddle
        fileInfo.font = .systemFont(ofSize:11);fileInfo.textColor = .tertiaryLabelColor;fileInfo.setContentHuggingPriority(.required,for:.horizontal)
        let local=NSTextField(labelWithString:"本地");local.font = .systemFont(ofSize:11);local.textColor = .tertiaryLabelColor
        let bottom=NSStackView(views:[spinner,local,status,NSView(),fileInfo]);bottom.spacing=9;bottom.translatesAutoresizingMaskIntoConstraints=false;outer.addSubview(bottom)
        NSLayoutConstraint.activate([breadcrumbBar.leadingAnchor.constraint(equalTo:outer.leadingAnchor),breadcrumbBar.trailingAnchor.constraint(equalTo:outer.trailingAnchor),breadcrumbBar.topAnchor.constraint(equalTo:outer.safeAreaLayoutGuide.topAnchor),breadcrumbBar.heightAnchor.constraint(equalToConstant:36),split.leadingAnchor.constraint(equalTo:outer.leadingAnchor),split.trailingAnchor.constraint(equalTo:outer.trailingAnchor),split.topAnchor.constraint(equalTo:breadcrumbBar.bottomAnchor),split.bottomAnchor.constraint(equalTo:divider.topAnchor),divider.leadingAnchor.constraint(equalTo:outer.leadingAnchor),divider.trailingAnchor.constraint(equalTo:outer.trailingAnchor),divider.bottomAnchor.constraint(equalTo:bottom.topAnchor,constant:-7),bottom.leadingAnchor.constraint(equalTo:outer.leadingAnchor,constant:14),bottom.trailingAnchor.constraint(equalTo:outer.trailingAnchor,constant:-14),bottom.bottomAnchor.constraint(equalTo:outer.bottomAnchor,constant:-7),bottom.heightAnchor.constraint(equalToConstant:18)])
        window.backgroundColor=ScopeTheme.chrome
        buildTreeUI();buildInspectorUI()
        welcome.orientation = .vertical;welcome.spacing=16;welcome.alignment = .centerX;welcome.translatesAutoresizingMaskIntoConstraints=false;outer.addSubview(welcome)
        let logo=NSImageView(image:NSImage(systemSymbolName:"curlybraces",accessibilityDescription:nil)!);logo.contentTintColor = .tertiaryLabelColor;logo.widthAnchor.constraint(equalToConstant:36).isActive=true;logo.heightAnchor.constraint(equalToConstant:36).isActive=true;logo.imageScaling = .scaleProportionallyUpOrDown
        let title=NSTextField(labelWithString:"粘贴，即刻读懂");title.font = .systemFont(ofSize:23,weight:.semibold)
        let info=NSTextField(wrappingLabelWithString:"按 ⌘V 或拖入 JSON 文件。\n嵌套字符串与图片，在原位置展开查看。");info.alignment = .center;info.font = .systemFont(ofSize:13);info.textColor = .secondaryLabelColor
        let paste=button("粘贴 JSON  ⌘V","doc.on.clipboard",#selector(pasteJSON));paste.bezelColor = .controlAccentColor
        let open=button("打开文件…","folder",#selector(openFile));let actions=NSStackView(views:[paste,open]);actions.spacing=10
        let privacy=NSTextField(labelWithString:"本地处理 · 不记录查看历史");privacy.font = .systemFont(ofSize:11);privacy.textColor = .tertiaryLabelColor
        for v in [logo,title,info,actions,privacy]{welcome.addArrangedSubview(v)}
        NSLayoutConstraint.activate([welcome.centerXAnchor.constraint(equalTo:outer.centerXAnchor),welcome.centerYAnchor.constraint(equalTo:outer.centerYAnchor),welcome.widthAnchor.constraint(lessThanOrEqualTo:outer.widthAnchor,constant:-60)])
        split.isHidden=true;breadcrumbBar.isHidden=true;window.toolbar=toolbar
        NotificationCenter.default.addObserver(forName:NSWindow.didBecomeMainNotification,object:window,queue:.main){[weak self] _ in
            guard let self else{return};self.refreshPathMenu();guard !self.didSetInitialSplit else{return};self.didSetInitialSplit=true
            DispatchQueue.main.async{self.window?.contentView?.layoutSubtreeIfNeeded();let saved=UserDefaults.standard.double(forKey:"treeFraction");let f=saved>0 ? saved:0.43;self.split.setPosition(self.split.bounds.width*f,ofDividerAt:0)}
        }
    }
    func buildTreeUI(){
        search.placeholderString="查找字段或值  ⌘F";search.delegate=self;search.sendsSearchStringImmediately=true;search.controlSize = .small
        expandButton=button("","list.bullet.indent",#selector(collapseTree));expandButton.toolTip="展开全部 / 收起全部";expandButton.setAccessibilityLabel("收起全部")
        let tools=NSStackView(views:[search,expandButton!]);tools.spacing=8;tools.translatesAutoresizingMaskIntoConstraints=false;left.addSubview(tools)
        searchCount.font = .systemFont(ofSize:11);searchCount.textColor = .secondaryLabelColor
        searchScope.addItems(withTitles:["整个文档","当前分支"]);searchScope.controlSize = .mini;searchScope.target=self;searchScope.action=#selector(changeSearchScope)
        let clear=button("清除","xmark",#selector(clearSearch));searchTools.orientation = .horizontal;searchTools.spacing=7;searchTools.translatesAutoresizingMaskIntoConstraints=false
        for v in [searchCount,NSView(),searchScope,clear]{searchTools.addArrangedSubview(v)}
        left.addSubview(searchTools);searchTools.isHidden=true;searchToolsHeight=searchTools.heightAnchor.constraint(equalToConstant:0);searchToolsHeight?.isActive=true
        treeScroll.translatesAutoresizingMaskIntoConstraints=false;treeScroll.hasVerticalScroller=true;treeScroll.hasHorizontalScroller=false;treeScroll.autohidesScrollers=true;treeScroll.drawsBackground=true;treeScroll.backgroundColor = ScopeTheme.soft
        outline.rowHeight=UserDefaults.standard.bool(forKey:"comfortableRows") ? 30:26;outline.indentationPerLevel=15;outline.intercellSpacing=NSSize(width:0,height:0);outline.style = .plain;outline.headerView=nil
        let column=NSTableColumn(identifier:NSUserInterfaceItemIdentifier("node"));column.minWidth=100;column.width=580;outline.addTableColumn(column);outline.outlineTableColumn=column
        outline.autoresizesOutlineColumn=false
        outline.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle;outline.autoresizingMask=[.width];outline.dataSource=self;outline.delegate=self;outline.allowsEmptySelection=false
        outline.backgroundColor = ScopeTheme.soft;treeScroll.documentView=outline;left.addSubview(treeScroll)
        outline.onPreview={[weak self] in self?.showQuickPreview()};outline.onEdit={[weak self] in self?.editNode()}
        let context=NSMenu();context.delegate=self;outline.menu=context
        NSLayoutConstraint.activate([tools.leadingAnchor.constraint(equalTo:left.leadingAnchor,constant:10),tools.trailingAnchor.constraint(equalTo:left.trailingAnchor,constant:-8),tools.topAnchor.constraint(equalTo:left.topAnchor,constant:8),tools.heightAnchor.constraint(equalToConstant:28),searchTools.leadingAnchor.constraint(equalTo:tools.leadingAnchor),searchTools.trailingAnchor.constraint(equalTo:tools.trailingAnchor),searchTools.topAnchor.constraint(equalTo:tools.bottomAnchor,constant:4),treeScroll.leadingAnchor.constraint(equalTo:left.leadingAnchor),treeScroll.trailingAnchor.constraint(equalTo:left.trailingAnchor),treeScroll.topAnchor.constraint(equalTo:searchTools.bottomAnchor,constant:5),treeScroll.bottomAnchor.constraint(equalTo:left.bottomAnchor)])
        searchTools.setContentHuggingPriority(.required,for:.vertical)
        treeScroll.contentView.postsBoundsChangedNotifications=true
        NotificationCenter.default.addObserver(forName:NSView.boundsDidChangeNotification,object:treeScroll.contentView,queue:.main){[weak self] _ in self?.scheduleVisibleExpansion()}
    }
    func buildInspectorUI(){
        tabs.selectedSegment=0;tabs.target=self;tabs.action=#selector(changePreview);tabs.controlSize = .small
        modes.addItems(withTitles:ContentMode.allCases.map{$0.rawValue});modes.target=self;modes.action=#selector(changeContentMode);modes.controlSize = .small;modes.widthAnchor.constraint(lessThanOrEqualToConstant:88).isActive=true
        editButton=button("编辑","pencil",#selector(editNode));editButton.toolTip="原始值双击编辑 · ⌘E"
        let copy=button("复制值","doc.on.doc",#selector(copyValue));copy.toolTip="复制解码后的值 ⇧⌘C"
        let more=NSPopUpButton(frame:.zero,pullsDown:true);more.addItem(withTitle:"更多");more.controlSize = .small
        let menu=more.menu!;for (title,action) in [("复制字段名",#selector(copyKey)),("复制原始 JSON",#selector(copyRaw)),("复制解析后的 JSON",#selector(copyParsed)),("导出当前节点…",#selector(exportNode)),("放大预览",#selector(showQuickPreview))]{let item=NSMenuItem(title:title,action:action,keyEquivalent:"");item.target=self;menu.addItem(item)}
        let tools=NSStackView(views:[tabs,modes,NSView(),editButton!,copy,more]);tools.spacing=7
        for mode in DraftMode.allCases{editModes.addItem(withTitle:mode.rawValue)};editModes.target=self;editModes.action=#selector(changeDraftMode);editModes.controlSize = .small
        editHint.font = .systemFont(ofSize:11);editHint.textColor = .secondaryLabelColor;editHint.lineBreakMode = .byTruncatingTail
        editBar.orientation = .horizontal;editBar.spacing=9;editBar.addArrangedSubview(editModes);editBar.addArrangedSubview(editHint);editBar.addArrangedSubview(NSView());editBar.isHidden=true
        imageTools.orientation = .horizontal;imageTools.spacing=7
        for v in [button("−","minus",#selector(zoomOut)),button("＋","plus",#selector(zoomIn)),button("适合窗口","arrow.down.right.and.arrow.up.left",#selector(zoomFit)),button("重试","arrow.clockwise",#selector(retryImage)),button("原图","arrow.up.right.square",#selector(openImage))]{imageTools.addArrangedSubview(v)};imageTools.isHidden=true
        loadResourceButton=button("加载内容","arrow.down.circle",#selector(loadResource));loadResourceButton.toolTip="读取链接，按实际内容识别 JSON、文本、HTML、Markdown 或图片"
        openResourceJSONButton=button("作为 JSON 打开","curlybraces",#selector(openResourceJSON));openResourceJSONButton.isHidden=true
        resourceTools.orientation = .horizontal;resourceTools.spacing=7;resourceTools.detachesHiddenViews=true
        for v in [loadResourceButton!,button("浏览器打开","arrow.up.right.square",#selector(openResource)),openResourceJSONButton!]{resourceTools.addArrangedSubview(v)};resourceTools.isHidden=true
        ocrTools.orientation = .horizontal;ocrTools.spacing=7;ocrTools.addArrangedSubview(button("关联图片…","photo",#selector(attachOCRImage)));let ocrHint=NSTextField(labelWithString:"点击识别框查看文字并定位 JSON");ocrHint.font = .systemFont(ofSize:11);ocrHint.textColor=ScopeTheme.muted;ocrTools.addArrangedSubview(ocrHint);ocrTools.isHidden=true
        let top=NSStackView(views:[tools,editBar,imageTools,resourceTools,ocrTools]);top.orientation = .vertical;top.detachesHiddenViews=true;top.alignment = .leading;top.spacing=7;top.translatesAutoresizingMaskIntoConstraints=false;right.addSubview(top)
        for row in [tools,editBar,imageTools,resourceTools,ocrTools]{row.widthAnchor.constraint(equalTo:top.widthAnchor).isActive=true}
        errorLabel.font = .systemFont(ofSize:11);errorLabel.textColor = .systemRed;errorLabel.isHidden=true;errorLabel.translatesAutoresizingMaskIntoConstraints=false
        applyButton=button("应用  ⌘↩","checkmark",#selector(applyCurrentDraft));applyButton.bezelColor = .controlAccentColor
        let cancel=button("取消","xmark",#selector(cancelDraft));let hint=NSTextField(labelWithString:"⌘S 应用并保存");hint.font = .systemFont(ofSize:11);hint.textColor = .secondaryLabelColor
        editFooter.orientation = .horizontal;editFooter.spacing=9;for v in [hint,NSView(),cancel,applyButton!]{editFooter.addArrangedSubview(v)};editFooter.isHidden=true
        details.font = .systemFont(ofSize:11);details.textColor = .secondaryLabelColor;details.lineBreakMode = .byTruncatingMiddle
        let bottom=NSStackView(views:[errorLabel,editFooter,details]);bottom.orientation = .vertical;bottom.detachesHiddenViews=true;bottom.alignment = .leading;bottom.spacing=8;bottom.translatesAutoresizingMaskIntoConstraints=false;right.addSubview(bottom)
        for v in [errorLabel,editFooter,details]{v.widthAnchor.constraint(equalTo:bottom.widthAnchor).isActive=true}
        rawScroll.translatesAutoresizingMaskIntoConstraints=false;rawScroll.hasVerticalScroller=true;rawScroll.autohidesScrollers=true;rawScroll.documentView=rawText
        rawText.backgroundColor=ScopeTheme.background;rawText.isEditable=false;rawText.isSelectable=true;rawText.isRichText=false;rawText.font = .monospacedSystemFont(ofSize:13,weight:.regular);rawText.textContainerInset=NSSize(width:24,height:20);rawText.autoresizingMask=[.width];rawText.isVerticallyResizable=true;rawText.isHorizontallyResizable=false;rawText.textContainer?.widthTracksTextView=true
        rawText.layoutManager?.allowsNonContiguousLayout=true;rawText.isContinuousSpellCheckingEnabled=false;rawText.delegate=self;rawText.allowsUndo=true;rawText.isAutomaticQuoteSubstitutionEnabled=false;rawText.isAutomaticDashSubstitutionEnabled=false;rawText.isAutomaticTextReplacementEnabled=false;rawText.isAutomaticSpellingCorrectionEnabled=false;rawText.setAccessibilityLabel("原始值正文，双击直接编辑")
        rawText.onBeginEdit={[weak self] caret,scroll in self?.beginInlineEdit(caret:caret,scroll:scroll)};rawText.onApply={[weak self] in self?.applyCurrentDraft()};rawText.onLeave={[weak self] in self?.saveCurrentScroll();self?.window?.makeFirstResponder(self?.outline)}
        web.translatesAutoresizingMaskIntoConstraints=false;right.addSubview(web);right.addSubview(rawScroll)
        NSLayoutConstraint.activate([top.leadingAnchor.constraint(equalTo:right.leadingAnchor,constant:12),top.trailingAnchor.constraint(equalTo:right.trailingAnchor,constant:-12),top.topAnchor.constraint(equalTo:right.topAnchor,constant:8),tools.heightAnchor.constraint(equalToConstant:28),bottom.leadingAnchor.constraint(equalTo:right.leadingAnchor,constant:14),bottom.trailingAnchor.constraint(equalTo:right.trailingAnchor,constant:-14),bottom.bottomAnchor.constraint(equalTo:right.bottomAnchor,constant:-9),web.topAnchor.constraint(equalTo:top.bottomAnchor,constant:8),web.leadingAnchor.constraint(equalTo:right.leadingAnchor),web.trailingAnchor.constraint(equalTo:right.trailingAnchor),web.bottomAnchor.constraint(equalTo:bottom.topAnchor,constant:-10),rawScroll.leadingAnchor.constraint(equalTo:web.leadingAnchor),rawScroll.trailingAnchor.constraint(equalTo:web.trailingAnchor),rawScroll.topAnchor.constraint(equalTo:web.topAnchor),rawScroll.bottomAnchor.constraint(equalTo:web.bottomAnchor)])
    }
    func toolbarDefaultItemIdentifiers(_ toolbar:NSToolbar)->[NSToolbarItem.Identifier]{[.init("tree"),.init("open"),.init("paste"),.flexibleSpace,.init("undo"),.init("redo"),.init("save")]}
    func toolbarAllowedItemIdentifiers(_ toolbar:NSToolbar)->[NSToolbarItem.Identifier]{toolbarDefaultItemIdentifiers(toolbar)+[.init("drafts")]}
    func toolbar(_ toolbar:NSToolbar,itemForItemIdentifier id:NSToolbarItem.Identifier,willBeInsertedIntoToolbar flag:Bool)->NSToolbarItem? {
        let view:NSButton
        switch id.rawValue {case "tree":view=button("","sidebar.left",#selector(toggleTree));view.toolTip="显示或隐藏结构树";view.setAccessibilityLabel("显示或隐藏结构树")
        case "open":view=button("打开","folder",#selector(openFile));view.toolTip="打开文件 ⌘O"
        case "paste":view=button("粘贴","doc.on.clipboard",#selector(pasteJSON));view.toolTip="粘贴 JSON ⌘V"
        case "drafts":guard let draftButton else{return nil};view=draftButton
        case "undo":guard let undoButton else{return nil};view=undoButton
        case "redo":guard let redoButton else{return nil};view=redoButton
        case "save":guard let saveButton else{return nil};view=saveButton
        default:return nil}
        let item=NSToolbarItem(itemIdentifier:id);item.view=view;item.label=view.title.isEmpty ? (view.toolTip ?? id.rawValue):view.title;item.paletteLabel=item.label;return item
    }
    func splitView(_ view:NSSplitView,resizeSubviewsWithOldSize oldSize:NSSize){
        guard view.subviews.count==2 else{return};let total=max(0,view.bounds.width-view.dividerThickness)
        if treeHidden{view.subviews[0].frame=NSRect(x:0,y:0,width:0,height:view.bounds.height);view.subviews[1].frame=view.bounds;return}
        let fraction=oldSize.width>view.dividerThickness ? view.subviews[0].frame.width/(oldSize.width-view.dividerThickness):0.43
        let width=max(300,min(total-520,total*fraction));view.subviews[0].frame=NSRect(x:0,y:0,width:width,height:view.bounds.height);view.subviews[1].frame=NSRect(x:width+view.dividerThickness,y:0,width:max(0,total-width),height:view.bounds.height)
    }
    func splitView(_ view:NSSplitView,constrainMinCoordinate proposedMinimumPosition:CGFloat,ofSubviewAt dividerIndex:Int)->CGFloat{treeHidden ? 0:300}
    func splitView(_ view:NSSplitView,constrainMaxCoordinate proposedMaximumPosition:CGFloat,ofSubviewAt dividerIndex:Int)->CGFloat{view.bounds.width-520}
    func splitViewDidResizeSubviews(_ notification:Notification){guard !treeHidden,split.bounds.width>0 else{return};let fraction=left.frame.width/split.bounds.width;if fraction>0.15 && fraction<0.85{savedTreeFraction=fraction;UserDefaults.standard.set(fraction,forKey:"treeFraction")}}
    @objc func toggleTree(){treeHidden.toggle();left.isHidden=treeHidden;if !treeHidden{split.setPosition(split.bounds.width*savedTreeFraction,ofDividerAt:0)};split.adjustSubviews()}
    @objc func toggleDensity(){let comfortable=outline.rowHeight<29;outline.rowHeight=comfortable ? 30:26;UserDefaults.standard.set(comfortable,forKey:"comfortableRows");outline.noteHeightOfRows(withIndexesChanged:IndexSet(integersIn:0..<outline.numberOfRows))}
}
