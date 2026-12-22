import AppKit

let directory = URL(fileURLWithPath:".build/Pano.iconset")
try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
for points in [16,32,128,256,512] {
    for scale in [1,2] {
        let pixels = points*scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:pixels,pixelsHigh:pixels,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        let gc = NSGraphicsContext(bitmapImageRep:bitmap)!
        NSGraphicsContext.current = gc
        gc.cgContext.scaleBy(x:CGFloat(pixels)/1024,y:CGFloat(pixels)/1024)
        func rect(_ x:Int,_ y:Int,_ w:Int,_ h:Int,_ radius:Int) -> NSBezierPath {
            NSBezierPath(roundedRect:NSRect(x:x,y:y,width:w,height:h),xRadius:CGFloat(radius),yRadius:CGFloat(radius))
        }
        let tile = rect(92,92,840,840,190)
        gc.cgContext.setShadow(offset:CGSize(width:0,height:-13),blur:27,color:NSColor.black.withAlphaComponent(0.23).cgColor)
        NSGradient(starting:NSColor(srgbRed:0.19,green:0.75,blue:1,alpha:1),ending:NSColor(srgbRed:0.16,green:0.24,blue:0.87,alpha:1))!.draw(in:tile,angle:-70)
        NSColor.white.setFill()
        rect(340,219,408,486,72).fill()
        NSColor.white.withAlphaComponent(0.8).setStroke()
        let back = NSBezierPath()
        back.move(to:NSPoint(x:286,y:373))
        back.line(to:NSPoint(x:286,y:700))
        back.curve(to:NSPoint(x:355,y:769),controlPoint1:NSPoint(x:286,y:741),controlPoint2:NSPoint(x:312,y:769))
        back.line(to:NSPoint(x:627,y:769))
        back.lineWidth = 46
        back.lineCapStyle = .round
        back.stroke()
        gc.cgContext.setShadow(offset:.zero,blur:0,color:nil)
        NSColor(srgbRed:0.19,green:0.49,blue:0.97,alpha:1).setFill()
        for i in 0...2 { rect(419,540-i*92,i == 2 ? 144 : 250,40,20).fill() }
        NSGraphicsContext.current = nil
        let filename = "icon_\(points)x\(points)" + (scale == 2 ? "@2x" : "") + ".png"
        try bitmap.representation(using:.png,properties:[:])!.write(to:directory.appendingPathComponent(filename))
    }
}
