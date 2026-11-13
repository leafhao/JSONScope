import AppKit

/// A draft stays open on a validation error; applying is the only operation that changes a document.
final class TextSheet:NSWindowController,NSWindowDelegate {
    let editor=NSTextView(),modes=NSPopUpButton(),errorLabel=NSTextField(wrappingLabelWithString:"")
    let applyButton=NSButton(title:"应用修改",target:nil,action:nil)
    let cancelButton=NSButton(title:"取消",target:nil,action:nil)
    var texts:[String],hints:[String]
    var modeIndex=0,busy=false
    var submit:((String,Int,@escaping(Error?)->Void)->Void)?
    var finished:(()->Void)?
    init(title:String,modeTitles:[String],texts:[String],hints:[String],applyTitle:String="应用修改") {
        self.texts=texts;self.hints=hints
        let w=NSWindow(contentRect:NSRect(x:0,y:0,width:900,height:620),styleMask:[.titled,.resizable,.closable],backing:.buffered,defer:false)
        super.init(window:w);w.title=title;w.minSize=NSSize(width:650,height:420);w.delegate=self
        let content=NSView();w.contentView=content
        let stack=NSStackView();stack.orientation = .vertical;stack.alignment = .leading;stack.spacing=12;stack.translatesAutoresizingMaskIntoConstraints=false;content.addSubview(stack)
        NSLayoutConstraint.activate([stack.leadingAnchor.constraint(equalTo:content.leadingAnchor,constant:20),stack.trailingAnchor.constraint(equalTo:content.trailingAnchor,constant:-20),stack.topAnchor.constraint(equalTo:content.topAnchor,constant:18),stack.bottomAnchor.constraint(equalTo:content.bottomAnchor,constant:-18)])
        modes.addItems(withTitles:modeTitles);modes.target=self;modes.action=#selector(changeModeSelection)
        let hint=NSTextField(wrappingLabelWithString:hints[0]);hint.identifier=NSUserInterfaceItemIdentifier("hint");hint.font = .systemFont(ofSize:12);hint.textColor = .secondaryLabelColor
        stack.addArrangedSubview(modes);stack.addArrangedSubview(hint);hint.widthAnchor.constraint(equalTo:stack.widthAnchor).isActive=true
        let scroll=NSScrollView();scroll.hasVerticalScroller=true;scroll.borderType = .bezelBorder;scroll.documentView=editor;stack.addArrangedSubview(scroll)
        scroll.widthAnchor.constraint(equalTo:stack.widthAnchor).isActive=true;scroll.heightAnchor.constraint(greaterThanOrEqualToConstant:240).isActive=true
        editor.isRichText=false;editor.font = .monospacedSystemFont(ofSize:13,weight:.regular);editor.textContainerInset=NSSize(width:12,height:12)
        editor.autoresizingMask=[.width];editor.isVerticallyResizable=true;editor.isHorizontallyResizable=false;editor.textContainer?.widthTracksTextView=true
        editor.allowsUndo=true;editor.isAutomaticQuoteSubstitutionEnabled=false;editor.isAutomaticDashSubstitutionEnabled=false;editor.isAutomaticTextReplacementEnabled=false;editor.isAutomaticSpellingCorrectionEnabled=false
        editor.string=texts[0];editor.setAccessibilityLabel("JSON 编辑内容")
        errorLabel.textColor = .systemRed;errorLabel.font = .systemFont(ofSize:12);stack.addArrangedSubview(errorLabel);errorLabel.widthAnchor.constraint(equalTo:stack.widthAnchor).isActive=true
        applyButton.title=applyTitle;applyButton.target=self;applyButton.action=#selector(apply);applyButton.bezelStyle = .rounded;applyButton.keyEquivalent="\r"
        cancelButton.target=self;cancelButton.action=#selector(cancel);cancelButton.bezelStyle = .rounded;cancelButton.keyEquivalent="\u{1b}"
        let buttons=NSStackView(views:[NSView(),cancelButton,applyButton]);buttons.spacing=10;stack.addArrangedSubview(buttons);buttons.widthAnchor.constraint(equalTo:stack.widthAnchor).isActive=true
    }
    required init?(coder:NSCoder){fatalError()}
    func begin(on parent:NSWindow){parent.beginSheet(window!);window?.makeFirstResponder(editor)}
    @objc func changeModeSelection(){
        let next=modes.indexOfSelectedItem
        guard next != modeIndex else{return}
        texts[modeIndex]=editor.string
        // Each mode keeps its own draft. Switching modes never discards what was typed.
        modeIndex=next;editor.string=texts[next];editor.undoManager?.removeAllActions();errorLabel.stringValue=""
        if let content=window?.contentView?.subviews.first as? NSStackView,let hint=content.arrangedSubviews.first(where:{$0.identifier?.rawValue=="hint"}) as? NSTextField {hint.stringValue=hints[next]}
    }
    @objc func apply(){
        guard !busy else{return};busy=true;applyButton.isEnabled=false;cancelButton.isEnabled=false;modes.isEnabled=false;editor.isEditable=false;errorLabel.stringValue="正在校验并更新…"
        submit?(editor.string,modeIndex){[weak self] error in
            guard let self else{return}
            self.busy=false
            if let error {self.errorLabel.stringValue=error.localizedDescription;self.applyButton.isEnabled=true;self.cancelButton.isEnabled=true;self.modes.isEnabled=true;self.editor.isEditable=true}
            else{self.end()}
        }
    }
    @objc func cancel(){guard !busy else{return};end()}
    func windowShouldClose(_ sender:NSWindow)->Bool{cancel();return false}
    func end(){if let w=window{w.sheetParent?.endSheet(w);w.orderOut(nil)};finished?()}
}
