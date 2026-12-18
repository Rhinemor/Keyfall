import AppKit

func col(_ v:Int,_ a:CGFloat=1)->NSColor {
    NSColor(srgbRed:CGFloat(v>>16&255)/255,green:CGFloat(v>>8&255)/255,blue:CGFloat(v&255)/255,alpha:a)
}
let root = URL(fileURLWithPath:CommandLine.arguments[1])
func create(_ size:Int,_ name:String) throws {
    let pixels = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:size,pixelsHigh:size,bitsPerSample:8,
                                  samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    let ctx=NSGraphicsContext(bitmapImageRep:pixels)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current=ctx
    ctx.cgContext.scaleBy(x:CGFloat(size)/1024,y:CGFloat(size)/1024)
    func shape(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ r:CGFloat)->NSBezierPath {
        NSBezierPath(roundedRect:NSRect(x:x,y:y,width:w,height:h),xRadius:r,yRadius:r)
    }
    let base=shape(97,97,830,830,192)
    NSGraphicsContext.saveGraphicsState()
    let shadow=NSShadow()
    shadow.shadowColor=col(0x030711,0.42)
    shadow.shadowOffset=NSSize(width:0,height:-20)
    shadow.shadowBlurRadius=CGFloat(size)*0.027
    shadow.set()
    col(0x101A29).setFill()
    base.fill()
    NSGraphicsContext.restoreGraphicsState()
    base.addClip()
    NSGradient(starting:col(0x0C1120),ending:col(0x293950))!.draw(in:base,angle:83)
    NSGradient(starting:col(0x1C958E,0.48),ending:col(0x1C958E,0))!.draw(fromCenter:NSPoint(x:686,y:436),radius:0,toCenter:NSPoint(x:686,y:436),radius:485,options:[])
    NSGradient(starting:col(0x3064CE,0.48),ending:col(0x3064CE,0))!.draw(fromCenter:NSPoint(x:278,y:458),radius:0,toCenter:NSPoint(x:278,y:458),radius:405,options:[])
    func tile(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ r:CGFloat,_ bottom:Int,_ top:Int,_ glow:Bool=false) {
        let p=shape(x,y,w,h,r)
        if glow {
            NSGraphicsContext.saveGraphicsState()
            let s=NSShadow()
            s.shadowColor=col(bottom,0.58)
            s.shadowOffset = .zero
            s.shadowBlurRadius=CGFloat(size)*0.038
            s.set()
            col(bottom).setFill()
            p.fill()
            NSGraphicsContext.restoreGraphicsState()
        }
        NSGradient(starting:col(bottom),ending:col(top))!.draw(in:p,angle:90)
        col(0xFFFFFF,0.36).setStroke()
        p.lineWidth=3
        p.stroke()
    }
    for i in 0..<4 {
        tile(209+155*CGFloat(i),227,141,214,21,0xC6D9F0,0xFFFFFF)
    }
    for i in [0,1] {
        let p=shape(315+CGFloat(i)*155,310,82,150,14)
        col(0x0F1928).setFill()
        p.fill()
        NSGradient(starting:col(0x384353),ending:col(0x0F1823))!.draw(in:shape(322+CGFloat(i)*155,322,68,124,9),angle:90)
    }
    tile(224,484,111,135,32,0xA6D9FF,0x4F8FFF,true)
    tile(379,643,111,155,32,0x91BEFF,0x6683FF,true)
    tile(534,484,111,241,32,0xA0FFE6,0x24D8AC,true)
    tile(689,630,111,115,32,0x8EFFCF,0x32C99D,true)
    col(0xD6E8FF,0.16).setStroke()
    base.lineWidth=10
    base.stroke()
    NSGraphicsContext.restoreGraphicsState()
    try pixels.representation(using:.png,properties:[:])!.write(to:root.appendingPathComponent(name))
}
for s in [16,32,128,256,512] {
    try create(s,"icon_\(s)x\(s).png")
    try create(s*2,"icon_\(s)x\(s)@2x.png")
}
