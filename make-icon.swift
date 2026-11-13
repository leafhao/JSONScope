import AppKit
let output=CommandLine.arguments[1]
let image=NSImage(size:NSSize(width:1024,height:1024))
image.lockFocus()
let rect=NSRect(x:90,y:90,width:844,height:844)
let shape=NSBezierPath(roundedRect:rect,xRadius:184,yRadius:184)
NSGradient(starting:NSColor(calibratedRed:0.40,green:0.35,blue:0.91,alpha:1),ending:NSColor(calibratedRed:0.24,green:0.20,blue:0.60,alpha:1))!.draw(in:shape,angle:270)
let text="{ }" as NSString
let attr:[NSAttributedString.Key:Any]=[.font:NSFont.monospacedSystemFont(ofSize:420,weight:.medium),.foregroundColor:NSColor.white]
let size=text.size(withAttributes:attr);text.draw(at:NSPoint(x:(1024-size.width)/2,y:(1024-size.height)/2+26),withAttributes:attr)
let line=NSBezierPath();line.move(to:NSPoint(x:375,y:296));line.line(to:NSPoint(x:649,y:296));line.lineWidth=24;line.lineCapStyle = .round;NSColor.white.withAlphaComponent(0.55).setStroke();line.stroke()
image.unlockFocus()
let directory=URL(fileURLWithPath:output);try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
for n in [16,32,128,256,512]{for scale in [1,2]{
 let pixels=n*scale
 let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:pixels,pixelsHigh:pixels,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
 NSGraphicsContext.saveGraphicsState();NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:rep)
 image.draw(in:NSRect(x:0,y:0,width:pixels,height:pixels));NSGraphicsContext.restoreGraphicsState()
 try rep.representation(using:.png,properties:[:])!.write(to:directory.appendingPathComponent("icon_\(n)x\(n)\(scale==2 ? "@2x":"").png"))
}}
