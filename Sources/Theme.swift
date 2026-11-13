import AppKit

enum ScopeTheme {
    static func color(_ light:UInt32,_ dark:UInt32)->NSColor {NSColor(name:nil){appearance in
        let hex=appearance.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua ? dark:light
        return NSColor(srgbRed:CGFloat((hex>>16)&255)/255,green:CGFloat((hex>>8)&255)/255,blue:CGFloat(hex&255)/255,alpha:1)
    }}
    static let background=color(0xffffff,0x1e1f22),soft=color(0xfafafb,0x242528),chrome=color(0xf5f5f6,0x292a2d)
    static let text=color(0x25262b,0xe8e9ed),muted=color(0x737782,0xa1a5af)
    static let blue=color(0x255ed5,0x8ab3ff),green=color(0x24764e,0x85cba5),red=color(0xb52d40,0xff9ba9),selected=color(0xeaf1ff,0x293b58)
}
final class ScopeBackgroundView:NSView {
    override func draw(_ dirtyRect:NSRect){ScopeTheme.background.setFill();dirtyRect.fill()}
    override func viewDidChangeEffectiveAppearance(){super.viewDidChangeEffectiveAppearance();needsDisplay=true}
}
