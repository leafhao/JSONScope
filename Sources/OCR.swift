import Foundation
import WebKit

struct OCRRegion {
    let identity:NodeIdentity,text:String,points:[[Double]],score:Double?,page:String,level:String
}
struct OCRPreview {
    var regions:[OCRRegion]
    var pages:[[String:Any]]
    var selectedPage:String?=nil
    var truncated=false
    func payload()->[String:String] {
        let boxes=regions.enumerated().map{i,r -> [String:Any] in var box:[String:Any]=["index":i,"text":r.text,"points":r.points,"page":r.page,"level":r.level];if let score=r.score{box["score"]=score};return box}
        let data=(try? JSONSerialization.data(withJSONObject:["pages":pages,"boxes":boxes,"selectedPage":selectedPage ?? ""])) ?? Data()
        return ["mode":"ocr","text":String(decoding:data,as:UTF8.self),"notice":truncated ? "OCR 预览达到扫描上限，部分区域未显示；可选中较小分支继续查看。":""]
    }
}
enum OCRExtractor {
    static func fields(_ node:JSONNode)->[String:JSONNode] {
        let n=node.children()
        return Dictionary(n.filter{$0.groupStart==nil}.map{($0.label,$0)},uniquingKeysWith:{$1})
    }
    static func number(_ node:JSONNode?)->Double?{guard let node else{return nil};let n=Double(node.decodedValue());return n?.isFinite==true ? n:nil}
    static func text(_ node:JSONNode?,depth:Int=0)->String? {
        guard let node,depth<4 else{return nil}
        if node.isString{return String(node.decodedValue().prefix(4_000))}
        if node.token.kind==J_ARRAY{let values=node.children().prefix(128).compactMap{text($0,depth:depth+1)};return values.isEmpty ? nil:String(values.joined(separator:"\n").prefix(4_000))}
        return nil
    }
    static func image(_ value:String)->String? {
        if let url=webResourceURL(value){return url.absoluteString}
        if Base64Image.candidate(String(value.prefix(128))){return Base64Image.dataURL(value)}
        return nil
    }
    static func references(_ root:JSONNode)->[String:String] {
        var result:[String:String]=[:],visited=0
        func walk(_ node:JSONNode,_ inheritedID:String,depth:Int){
            guard visited<12_000,depth<24 else{return};visited += 1
            let f=fields(node),id=f["imageId"]?.decodedValue() ?? f["image_id"]?.decodedValue() ?? inheritedID
            for key in ["imageData","imageUrl","imageURL","image_url","url","src"] {
                if let field=f[key],field.isString,let url=image(field.decodedValue()){result[id.isEmpty ? "default":id]=url;break}
            }
            for child in node.children() where child.expandable{walk(child,id,depth:depth+1)}
        }
        walk(root,"",depth:0)
        let unique=Set(result.values);if unique.count==1{result["default"]=unique.first}
        return result
    }
    static func polygon(_ node:JSONNode)->[[Double]]? {
        let f=fields(node)
        for key in ["coord","contour","points","polygon","vertices","bbox","box","rect","boundingBox","bounding_box","location","boundingPoly"] {
            guard let value=f[key] else{continue}
            let children=value.children(),v=fields(value)
            if let vertices=v["vertices"],let result=pointArray(vertices){return result}
            if let points=pointArray(value){return points}
            let nums=children.compactMap{number($0)}
            if nums.count==4{let x=nums[0],y=nums[1],w=nums[2]-x,h=nums[3]-y;if w>0,h>0{return [[x,y],[x+w,y],[x+w,y+h],[x,y+h]]}}
            if nums.count>=6,nums.count%2==0{return stride(from:0,to:nums.count,by:2).map{[nums[$0],nums[$0+1]]}}
            if let x=number(v["x"] ?? v["left"]),let y=number(v["y"] ?? v["top"]),let w=number(v["width"]),let h=number(v["height"]),w>0,h>0{return [[x,y],[x+w,y],[x+w,y+h],[x,y+h]]}
        }
        return nil
    }
    static func pointArray(_ node:JSONNode)->[[Double]]? {
        let children=node.children();guard children.count>=3 else{return nil}
        var points:[[Double]]=[]
        for child in children {
            let f=fields(child),a=child.children()
            if let x=number(f["x"]),let y=number(f["y"]){points.append([x,y])}
            else if a.count==2,let x=number(a[0]),let y=number(a[1]){points.append([x,y])}else{return nil}
        }
        return points
    }
    static func make(_ root:JSONNode,references:[String:String])->OCRPreview? {
        var regions:[OCRRegion]=[],pages:[String:[String:Any]]=[:],visited=0
        func walk(_ node:JSONNode,_ imageID:String,_ page:String,detail inheritedDetail:Bool,depth:Int){
            guard visited<20_000,regions.count<2_000,depth<64 else{return};visited += 1
            let f=fields(node),id=f["imageId"]?.decodedValue() ?? f["image_id"]?.decodedValue() ?? imageID
            let type=f["type"]?.decodedValue() ?? ""
            let detail=["text_unit","char","word"].contains(type) || f["char"] != nil || f["word"] != nil || (inheritedDetail && !["paragraph","textline","text_block"].contains(type))
            var page=page
            if f["x"]==nil,f["left"]==nil,let width=number(f["width"]),let height=number(f["height"]),width>0,height>0 {
                page=id.isEmpty ? node.path:id
                pages[page]=["id":page,"width":width,"height":height,"image":references[id] ?? references["default"] ?? ""]
            }
            if let points=polygon(node),let value=text(f["text"] ?? f["words"] ?? f["transcription"] ?? f["description"] ?? (f["content"]?.isString==true ? f["content"]:nil)) {
                if pages[page]==nil{pages[page]=["id":page,"width":0,"height":0,"image":references[id] ?? references["default"] ?? ""]}
                regions.append(OCRRegion(identity:node.identity,text:value,points:points,score:number(f["confidence"] ?? f["score"] ?? f["probability"]),page:page,level:detail ? "detail":"block"))
            }
            for child in node.children() where child.expandable{walk(child,id,page,detail:detail,depth:depth+1)}
        }
        walk(root,"","page-1",detail:false,depth:0)
        guard !regions.isEmpty else{return nil}
        let used=Set(regions.map{$0.page})
        return OCRPreview(regions:regions,pages:pages.keys.sorted().filter{used.contains($0)}.compactMap{pages[$0]},truncated:visited>=20_000 || regions.count>=2_000)
    }
}

final class PreviewMessageRelay:NSObject,WKScriptMessageHandler {
    weak var owner:ViewerController?
    init(owner:ViewerController){self.owner=owner}
    func userContentController(_ userContentController:WKUserContentController,didReceive message:WKScriptMessage){
        guard message.frameInfo.isMainFrame,message.webView===owner?.web,let body=message.body as? [String:Any] else{return}
        if body["type"] as? String=="ocr-select",let index=body["index"] as? Int{owner?.selectOCRRegion(index)}
        if body["type"] as? String=="ocr-page",let page=body["page"] as? String,owner?.currentOCR?.pages.contains(where:{$0["id"] as? String==page})==true{owner?.currentOCR?.selectedPage=page}
    }
}
