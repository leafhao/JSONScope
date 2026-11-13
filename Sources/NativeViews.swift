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
        NSColor.controlAccentColor.withAlphaComponent(isEmphasized ? 0.16:0.09).setFill()
        NSBezierPath(roundedRect:bounds.insetBy(dx:3,dy:1),xRadius:5,yRadius:5).fill()
    }
}
final class TreeRow:NSTableCellView {
    let icon=NSImageView(),label=NSTextField(labelWithString:""),typeLabel=NSTextField(labelWithString:"")
    override init(frame:NSRect){
        super.init(frame:frame)
        for v in [icon,label,typeLabel]{v.translatesAutoresizingMaskIntoConstraints=false;addSubview(v)}
        label.maximumNumberOfLines=1;label.cell?.usesSingleLineMode=true;label.cell?.wraps=false
        label.lineBreakMode = .byTruncatingTail;label.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        typeLabel.font = .systemFont(ofSize:11);typeLabel.textColor = .secondaryLabelColor;typeLabel.lineBreakMode = .byTruncatingTail
        typeLabel.setContentCompressionResistancePriority(.required,for:.horizontal)
        icon.contentTintColor = .tertiaryLabelColor;icon.imageScaling = .scaleProportionallyDown
        NSLayoutConstraint.activate([icon.leadingAnchor.constraint(equalTo:leadingAnchor,constant:2),icon.widthAnchor.constraint(equalToConstant:15),icon.heightAnchor.constraint(equalToConstant:15),icon.centerYAnchor.constraint(equalTo:centerYAnchor),label.leadingAnchor.constraint(equalTo:icon.trailingAnchor,constant:6),label.trailingAnchor.constraint(equalTo:typeLabel.leadingAnchor,constant:-10),label.centerYAnchor.constraint(equalTo:centerYAnchor),typeLabel.trailingAnchor.constraint(equalTo:trailingAnchor,constant:-9),typeLabel.centerYAnchor.constraint(equalTo:centerYAnchor)])
    }
    required init?(coder:NSCoder){fatalError()}
    func configure(_ node:JSONNode,expanded:Bool,query:String,draftError:Bool?,hasDraft:Bool){
        icon.image=NSImage(systemSymbolName:node.typeSymbol,accessibilityDescription:nil)
        let font=NSFont.monospacedSystemFont(ofSize:12,weight:.regular)
        let key=node.label.replacingOccurrences(of:"\n",with:"↵").replacingOccurrences(of:"\t",with:"⇥")
        let text=NSMutableAttributedString(string:key,attributes:[.font:font,.foregroundColor:NSColor.labelColor])
        let value=node.inlineSummary(expanded:expanded).replacingOccurrences(of:"\r\n",with:"↵").replacingOccurrences(of:"\n",with:"↵").replacingOccurrences(of:"\r",with:"↵").replacingOccurrences(of:"\t",with:"⇥")
        if !value.isEmpty {
            text.append(NSAttributedString(string:": ",attributes:[.font:font,.foregroundColor:NSColor.tertiaryLabelColor]))
            let color:NSColor=node.token.kind==J_STRING ? .systemRed:node.token.kind==J_NUMBER ? .systemGreen:(node.token.kind==J_BOOL || node.token.kind==J_NULL) ? .systemBlue:.secondaryLabelColor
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
        typeLabel.textColor=node.embedded != nil ? .controlAccentColor:.secondaryLabelColor
        toolTip=NodePaths(node).logical;setAccessibilityLabel(key+(value.isEmpty ? "":": "+value)+" · "+node.compactType)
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
