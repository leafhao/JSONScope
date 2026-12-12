import AppKit
import WebKit

final class DropView:NSView {
    var onFiles:(([URL])->Void)?
    override init(frame:NSRect){super.init(frame:frame);registerForDraggedTypes([.fileURL])}
    required init?(coder:NSCoder){fatalError()}
    override func draggingEntered(_ sender:NSDraggingInfo)->NSDragOperation{.copy}
    override func performDragOperation(_ sender:NSDraggingInfo)->Bool {
        let urls=sender.draggingPasteboard.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL] ?? []
        guard !urls.isEmpty else{return false};onFiles?(urls);return true
    }
}
final class ScopeOutline:NSOutlineView {
    var onPreview:(()->Void)?,onEdit:(()->Void)?
    override func keyDown(with event:NSEvent){
        if event.keyCode==49,event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty {onPreview?();return}
        if event.keyCode==36 {onEdit?();return}
        super.keyDown(with:event)
    }
}
final class RawValueTextView:NSTextView {
    var onBeginEdit:((Int,NSPoint)->Void)?,onApply:(()->Void)?,onLeave:(()->Void)?
    var canBeginEdit=false
    override func mouseDown(with event:NSEvent){
        if event.clickCount==2,!isEditable,canBeginEdit {
            let point=convert(event.locationInWindow,from:nil)
            onBeginEdit?(characterIndexForInsertion(at:point),enclosingScrollView?.contentView.bounds.origin ?? .zero);return
        }
        super.mouseDown(with:event)
    }
    override func keyDown(with event:NSEvent){
        if isEditable,event.keyCode==36,event.modifierFlags.contains(.command){onApply?();return}
        if event.keyCode==53{onLeave?();return}
        super.keyDown(with:event)
    }
}
final class SourceRow:NSTableRowView {
    override var interiorBackgroundStyle:NSView.BackgroundStyle {.normal}
    override func drawSelection(in dirtyRect:NSRect){
        ScopeTheme.selected.setFill()
        NSBezierPath(roundedRect:bounds.insetBy(dx:3,dy:1),xRadius:5,yRadius:5).fill()
    }
}
final class TreeRow:NSTableCellView {
    let icon=NSImageView(),label=NSTextField(labelWithString:""),typeLabel=NSTextField(labelWithString:"")
    override init(frame:NSRect){
        super.init(frame:frame)
        for v in [icon,label,typeLabel]{addSubview(v)}
        label.maximumNumberOfLines=1;label.cell?.usesSingleLineMode=true;label.cell?.wraps=false
        label.lineBreakMode = .byTruncatingTail
        typeLabel.font = .systemFont(ofSize:11);typeLabel.textColor = ScopeTheme.muted;typeLabel.lineBreakMode = .byTruncatingTail
        icon.contentTintColor = .tertiaryLabelColor;icon.imageScaling = .scaleProportionallyDown
    }
    // The outline controls indentation and row height. Only the trailing type
    // needs measuring, regardless of the length of the key and inline value.
    override func layout(){
        super.layout()
        let width=max(0,bounds.width-32)
        // intrinsicContentSize excludes the text field's alignment insets.
        let insets=typeLabel.alignmentRectInsets
        let typeWidth=min(width,ceil(typeLabel.intrinsicContentSize.width+insets.left+insets.right)+2)
        let typeX=max(23,bounds.width-9-typeWidth)
        icon.frame=NSRect(x:2,y:floor((bounds.height-15)/2),width:15,height:15)
        label.frame=NSRect(x:23,y:floor((bounds.height-17)/2),width:max(0,typeX-33),height:17)
        typeLabel.frame=NSRect(x:typeX,y:floor((bounds.height-15)/2),width:typeWidth,height:15)
    }
    required init?(coder:NSCoder){fatalError()}
    func configure(_ node:JSONNode,expanded:Bool,query:String,draftError:Bool?,hasDraft:Bool){
        needsLayout=true
        icon.image=NSImage(systemSymbolName:node.typeSymbol,accessibilityDescription:nil)
        let font=NSFont.monospacedSystemFont(ofSize:12,weight:.regular)
        let key=node.label.replacingOccurrences(of:"\n",with:"↵").replacingOccurrences(of:"\t",with:"⇥")
        let text=NSMutableAttributedString(string:key,attributes:[.font:font,.foregroundColor:ScopeTheme.text])
        let value=node.inlineSummary(expanded:expanded).replacingOccurrences(of:"\r\n",with:"↵").replacingOccurrences(of:"\n",with:"↵").replacingOccurrences(of:"\r",with:"↵").replacingOccurrences(of:"\t",with:"⇥")
        if !value.isEmpty {
            text.append(NSAttributedString(string:": ",attributes:[.font:font,.foregroundColor:NSColor.tertiaryLabelColor]))
            let color:NSColor=node.token.kind==J_STRING ? ScopeTheme.green:(node.token.kind==J_NUMBER || node.token.kind==J_BOOL) ? ScopeTheme.blue:ScopeTheme.muted
            text.append(NSAttributedString(string:value,attributes:[.font:font,.foregroundColor:color]))
        }
        if hasDraft{text.append(NSAttributedString(string:"  ●",attributes:[.font:NSFont.systemFont(ofSize:10),.foregroundColor:draftError==true ? NSColor.systemRed:NSColor.controlAccentColor]))}
        if !query.isEmpty {
            let ns=text.string as NSString;var start=0
            while start<ns.length {
                let found=ns.range(of:query,options:[.caseInsensitive],range:NSRange(location:start,length:ns.length-start))
                if found.location==NSNotFound{break}
                text.addAttribute(.backgroundColor,value:NSColor.systemYellow.withAlphaComponent(0.24),range:found);start=NSMaxRange(found)
            }
        }
        label.attributedStringValue=text;typeLabel.stringValue=node.compactType
        typeLabel.textColor=node.embedded != nil ? ScopeTheme.blue:ScopeTheme.muted
        toolTip=node.logicalPath;setAccessibilityLabel(key+(value.isEmpty ? "":": "+value)+" · "+typeLabel.stringValue)
    }
}
final class QuickPanel:NSPanel {
    override func cancelOperation(_ sender:Any?){close()}
}
final class QuickPreview:NSWindowController,WKNavigationDelegate {
    let web=WKWebView(frame:.zero,configuration:{let c=WKWebViewConfiguration();c.websiteDataStore = .nonPersistent();return c}())
    let payload:[String:String]
    init(title:String,payload:[String:String]){
        self.payload=payload
        let panel=QuickPanel(contentRect:NSRect(x:0,y:0,width:900,height:700),styleMask:[.titled,.closable,.resizable,.utilityWindow],backing:.buffered,defer:false)
        panel.title=title;panel.isReleasedWhenClosed=false;super.init(window:panel);panel.center();panel.contentView=web;web.navigationDelegate=self
        if let url=Bundle.main.url(forResource:"index",withExtension:"html",subdirectory:"Preview"){web.loadFileURL(url,allowingReadAccessTo:url.deletingLastPathComponent())}
    }
    required init?(coder:NSCoder){fatalError()}
    func webView(_ webView:WKWebView,didFinish navigation:WKNavigation!){
        guard let data=try? JSONSerialization.data(withJSONObject:payload),let text=String(data:data,encoding:.utf8) else{return}
        web.evaluateJavaScript("window.renderPayload(\(text))")
    }
    func webView(_ webView:WKWebView,decidePolicyFor action:WKNavigationAction,decisionHandler:@escaping(WKNavigationActionPolicy)->Void){
        if action.navigationType == .linkActivated {if let u=action.request.url,["http","https"].contains(u.scheme ?? ""){NSWorkspace.shared.open(u)};decisionHandler(.cancel)}
        else{decisionHandler(action.request.url?.isFileURL==true || action.request.url?.absoluteString=="about:blank" ? .allow:.cancel)}
    }
}
