import Foundation

enum DraftMode:String,CaseIterable {case raw="原始 JSON",text="文本值",parsed="解析后的 JSON"}
struct NodeDraft {
    let identity:NodeIdentity
    let label:String
    let baseRaw:Data
    var text:String
    var initialText:String
    var isChanged:Bool {text != initialText}
    var mode:DraftMode = .raw
    var error:String?
    var version=0
    var selection=NSRange(location:0,length:0)
    var scroll=CGPoint.zero
    init(node:JSONNode,text:String,mode:DraftMode = .raw){
        identity=node.identity;label=node.label;let t=node.token
        baseRaw=node.document.data.subdata(in:Int(t.start)..<Int(t.end));self.text=text;self.initialText=text;self.mode=mode
    }
}
struct DraftFailure:LocalizedError {
    let identity:NodeIdentity
    let reason:String
    var errorDescription:String? {reason}
}
func draftReplacement(_ draft:NodeDraft)throws->Data {
    if draft.mode == .text {return try quotedJSON(draft.text)}
    let data=Data(draft.text.utf8)
    _=try JSONDocument(data:data,name:"编辑草稿");return data
}
func draftError(_ draft:NodeDraft,_ error:Error)->String {
    if case let JSONFailure.invalid(message,offset)=error {
        let bytes=Array(draft.text.utf8.prefix(max(0,offset))),prefix=String(decoding:bytes,as:UTF8.self)
        let lines=prefix.split(separator:"\n",omittingEmptySubsequences:false)
        return "第 \(lines.count) 行，第 \((lines.last?.utf16.count ?? 0)+1) 列 · \(message)"
    }
    return error.localizedDescription
}
struct DraftBatch {
    let document:JSONDocument
    let patches:[BytePatch]
}
/// Validate every draft before applying any of them. Disk writes happen only after this succeeds.
func applyDraftBatch(_ drafts:[NodeDraft],to original:JSONDocument)throws->DraftBatch {
    var replacements:[Data]=[]
    for (offset,draft) in drafts.enumerated() {
        if drafts[..<offset].contains(where:{addressContains($0.identity.address,draft.identity.address) || addressContains(draft.identity.address,$0.identity.address)}) {
            throw DraftFailure(identity:draft.identity,reason:"上级或下级节点仍有草稿，请先应用或取消")
        }
        do{replacements.append(try draftReplacement(draft))}
        catch{throw DraftFailure(identity:draft.identity,reason:draftError(draft,error))}
    }
    var working=original,patches:[BytePatch]=[]
    for (offset,draft) in drafts.enumerated(){
        if !draft.isChanged{continue}
        do {
            guard let (document,index)=working.locate(draft.identity.address) else{throw JSONFailure.invalid("原节点结构已变化，草稿已保留",0)}
            let t=document.token(index)
            guard document.data[Int(t.start)..<Int(t.end)].elementsEqual(draft.baseRaw) else{throw JSONFailure.invalid("原节点内容已变化，草稿已保留",0)}
            let target:JSONDocument,targetIndex:Int
            if draft.mode == .parsed {
                guard let inner=document.embeddedDocument(index) else{throw JSONFailure.invalid("当前值已不是 JSON 字符串",0)}
                target=inner;targetIndex=0
            }else{target=document;targetIndex=index}
            let edit=try editedDocument(root:working,target:target,index:targetIndex,replacement:replacements[offset])
            if edit.patch.before != edit.patch.after {working=edit.document;patches.append(edit.patch)}
        }catch{throw DraftFailure(identity:draft.identity,reason:draftError(draft,error))}
    }
    return DraftBatch(document:working,patches:patches)
}
