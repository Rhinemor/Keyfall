import AppKit
import MetalKit

struct Sprite {
    var rect: RGBA
    var top: RGBA
    var bottom: RGBA
    var shape: RGBA
}

struct Scene {
    var quads = [Sprite]()
    static let characters = Array("0123456789ABCDEFG♯-")
    let geometry: PianoGeometry
    let look: VisualSettings

    @inline(__always)
    mutating func add(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: RGBA,
                      to: RGBA? = nil, kind: Float = 0, radius: Float = 0, value: Float = 0) {
        guard w > 0, h > 0 else { return }
        quads.append(Sprite(rect: RGBA(Float(x),Float(y),Float(w),Float(h)),
                            top: color, bottom: to ?? color, shape: RGBA(kind,radius,value,0)))
    }
    mutating func label(_ text: String, x: CGFloat, y: CGFloat, size: CGFloat, color: RGBA) {
        let advance = size * 0.675
        var px = x - CGFloat(text.count - 1) * advance * 0.5
        for char in text {
            if let index = Scene.characters.firstIndex(of: char) {
                add(px - size*0.7, y - size*0.7, size*1.4, size*1.4, color, kind: 7, value: Float(index))
            }
            px += advance
        }
    }

    mutating func build(_ score: Score?, time: Double, mix: Mix, state: PlayState) {
        let g = geometry, w = g.size.width, h = g.strike, kw = g.keyWidth
        let now = time, scale = h / look.horizon
        quads.reserveCapacity(640)
        let backdrop = rgba(look.skin.lanes)
        let gridInk = (backdrop.x+backdrop.y+backdrop.z) > 1.68 ? rgba(0x141618) : rgba(0xBFC3CA)
        add(0,0,w,h,backdrop.dim(0.98),to:backdrop.brighten(0.019),kind:1)
        // The large C and F divisions follow the two groups of black keys.
        for key in g.white where key % 12 == 0 || key % 12 == 5 {
            let octave = key % 12 == 0
            let x = round(g.centers[key] - kw * 0.5)
            add(x-1,0,octave ? 2 : 1,h,rgba(0x141517,alpha:0.35))
            add(x,0,octave ? 1.5 : 1,h,gridInk.opacity(octave ? 0.22 : 0.092))
        }
        var lit: [Int:RGBA] = [:]
        if let score, mix.parts.count == score.parts.count {
            var measureLabels = [(String,CGFloat,CGFloat)]()
            if look.measures {
                let grid = score.beats(in: now...(now+look.horizon))
                var previousY = h + 100
                for beat in grid {
                    let y = h - (beat.time - now) * scale
                    if previousY - y < 9 && !beat.downbeat { continue }
                    if beat.downbeat && previousY - y < 3 { continue }
                    if beat.downbeat {
                        add(0,round(y),w,1.25,gridInk.opacity(0.16))
                        if y < h - 9 && y > 16 {
                            let number = String(beat.measure)
                            let px = 6 + 4.6 * CGFloat(number.count)
                            measureLabels.append((number,px,y-11))
                        }
                    } else {
                        add(0,round(y),w,0.5,gridInk.opacity(0.055))
                    }
                    previousY = y
                }
            }
            let notes = score.notes(in: now...(now+look.horizon))
            let solo = mix.solos
            var names = [(String,CGFloat,CGFloat,CGFloat)]()
            for isBlack in [false,true] {
                for n in notes {
                    guard n.end > now, g.range.contains(n.pitch), PianoGeometry.black(n.pitch) == isBlack,
                          mix.includes(n, in:score,soloActive:solo) else { continue }
                    let color = look.color(score.colorIndex(n))
                    let playing = n.start <= now + 0.0001
                    if playing { lit[n.pitch] = color }
                    let x = g.centers[n.pitch]
                    let width = max(3, kw * (isBlack ? 0.64 : 0.99) * look.noteWidth)
                    let end = h - (n.start - now) * scale
                    let height = max(3.2, (n.end-n.start)*scale - 0.5)
                    let top = end - height
                    let radius = Float(min(width * look.rounding, height/2))
                    let pigment = color.dim(isBlack ? 0.72 : 1)
                    if height > 5 && notes.count < 1500 {
                        add(x-width/2-1,top-0.1,width+2,height+1.5,rgba(0x0C0D0E,alpha:0.54),kind:10,radius:radius+1)
                    }
                    add(x - width/2, top, width, height, pigment.dim(0.97), to: pigment.brighten(0.05), kind:4,
                        radius: radius, value: playing ? Float(look.glow) : 0)
                    if look.names && width >= 10 && height >= 14 {
                        let size = min(12,max(7.5,width*(isBlack ? 0.54 : 0.58)))
                        let textY = min(end, h) - size * 0.81
                        if textY > max(top+size*0.49, 5) { names.append((noteName(n.pitch,octave:false),x,textY,size)) }
                    }
                }
            }
            for (s,x,y,sz) in names { label(s,x:x,y:y,size:sz,color:rgba(0x081722,alpha:0.86)) }
            for (s,x,y) in measureLabels {
                let outline = rgba(0x18181A,alpha:0.95)
                for offset in [-1.25,1.25] {
                    label(s,x:x+offset,y:y,size:14,color:outline)
                    label(s,x:x,y:y+offset,size:14,color:outline)
                }
                label(s,x:x,y:y,size:14,color:rgba(0xC5C6C9))
            }
        }
        for key in state.pressed where lit[key] == nil { lit[key] = rgba(0xFFD476) }
        let targets = state.waiting.reduce(into:[Int:RGBA]()) { $0[$1] = lit[$1] ?? rgba(0xFFBB65) }
        for key in state.waiting { lit.removeValue(forKey:key) }
        add(0,0,w,25,rgba(0x0D0D0E,alpha:0.40),to:rgba(0x0D0D0E,alpha:0))
        let felt = rgba(look.skin.felt), glow = Float(look.glow)
        add(0,h-4,w,4,felt.dim(0.67),to:felt)
        add(0,h-4,w,0.6,felt.brighten(0.3).opacity(0.57))
        for (pitch,color) in lit where g.range.contains(pitch) {
            let x = g.centers[pitch]
            add(x - 2*kw,h-2.8*kw,4*kw,5.6*kw,color.opacity(0.22*glow),kind:5)
            add(x - 1.28*kw,h-kw,2.56*kw,2*kw,color.opacity(0.48*glow),kind:5)
            let width = kw * (PianoGeometry.black(pitch) ? 0.61 : 0.95)
            add(x-width/2,h-4,width,4,color)
        }

        // All notes and the keys below use precisely the same centers.
        add(0,h,w,g.height,rgba(0x100F0F))
        for key in g.white {
            let r = g.rect(key)
            let col = lit[key]
            add(r.minX,r.minY,r.width,r.height,col?.brighten(0.12) ?? rgba(0xEFECE1),
                to:col ?? rgba(0xFFFDF3),kind:2,radius:Float(min(3,kw/8)),value:col == nil ? 0 : 1)
            if look.showOctaves && key % 12 == 0 && kw > 10 {
                let labelColor = key == 60 ? rgba(0x202B3A) : rgba(0x545353,alpha:0.84)
                label(noteName(key),x:g.centers[key],y:g.size.height-15,size:min(11,kw*0.47),color:labelColor)
                if key == 60 { add(g.centers[key]-1.7,g.size.height-28,3.4,3.4,rgba(0x3B5269),kind:10,radius:1.7) }
            }
        }
        for key in g.black {
            let r = g.rect(key)
            let col = lit[key]
            add(r.minX-2.8,h,r.width+5.6,r.height+4,rgba(0x17130F,alpha:0.095),kind:10,radius:3.6)
            add(r.minX-1.4,h,r.width+2.8,r.height+2,rgba(0x14100D,alpha:0.32),kind:10,radius:2.4)
            add(r.minX,h,r.width,r.height,col?.dim(0.55) ?? rgba(0x080809),
                to:col ?? rgba(0x242427),kind:3,radius:Float(min(2.4,kw/10)),value:col == nil ? 0 : 1)
        }
        for (pitch,color) in targets where g.range.contains(pitch) {
            let r = g.rect(pitch), d = min(23, r.width * 0.68)
            let y = r.maxY - max(17,0.22 * r.height)
            add(r.midX-d/2-1,y-d/2-1,d+2,d+2,color.dim(0.52),kind:10,radius:Float(d/2+1))
            add(r.midX-d/2,y-d/2,d,d,color,kind:10,radius:Float(d/2))
        }
        for (pitch,color) in lit where g.range.contains(pitch) {
            let x = g.centers[pitch]
            guard glow > 0 else { continue }
            let f = (PianoGeometry.black(pitch) ? kw * 0.64 : kw) * (0.5+look.glow*0.5)
            add(x-1.25*f,h-f*0.59,2.5*f,1.18*f,color.brighten(0.43).opacity(min(1,0.82*glow)),kind:6)
            add(x-0.8*f,h-4,1.6*f,8,rgba(0xFFFFFF,alpha:min(1,0.95*glow)),kind:6)
            add(x-1.1*f,h-0.9,2.2*f,1.8,color.brighten(0.8).opacity(min(1,glow)),kind:8)
        }
    }
}

final class WaterfallRenderer {
    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let atlas: MTLTexture

    init(device: MTLDevice, shader: URL) throws {
        self.device = device
        guard let queue = device.makeCommandQueue() else { throw KeyfallError("无法建立 Metal 队列。") }
        self.queue = queue
        let library = try device.makeLibrary(source: String(contentsOf: shader, encoding: .utf8), options: nil)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "waterfallVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "waterfallPixel")
        let attachment = descriptor.colorAttachments[0]!
        attachment.pixelFormat = .bgra8Unorm
        attachment.isBlendingEnabled = true
        attachment.sourceRGBBlendFactor = .sourceAlpha
        attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
        attachment.sourceAlphaBlendFactor = .one
        attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        atlas = try Self.characters(device)
    }

    private static func characters(_ device: MTLDevice) throws -> MTLTexture {
        let cell = 64, width = 8*cell, height = 4*cell
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.r8Unorm, width:width,height:height,mipmapped:false)
        descriptor.storageMode = .shared
        descriptor.usage = [.shaderRead]
        guard let tex = device.makeTexture(descriptor: descriptor),
              let ctx = CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:width,
                                  space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue) else {
            throw KeyfallError("无法初始化琴键标签。")
        }
        let font = NSFont.monospacedDigitSystemFont(ofSize: 44, weight: .semibold)
        for (i,c) in Scene.characters.enumerated() {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string:String(c),attributes:[
                .font:font, .foregroundColor:NSColor.white]))
            let bounds = CTLineGetBoundsWithOptions(line, [.useGlyphPathBounds])
            let centerX = CGFloat((i%8)*cell+cell/2)
            let centerY = CGFloat(height - (i/8)*cell-cell/2)
            ctx.textPosition = CGPoint(x:centerX-bounds.midX,y:centerY-bounds.midY)
            CTLineDraw(line,ctx)
        }
        tex.replace(region:MTLRegionMake2D(0,0,width,height),mipmapLevel:0,withBytes:ctx.data!,bytesPerRow:width)
        return tex
    }

    func render(_ scene: Scene, into texture: MTLTexture, drawable: MTLDrawable? = nil) {
        let g = scene.geometry
        guard g.size.width > 0, g.size.height > 0, !scene.quads.isEmpty else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0.04,0.05,0.09,1)
        guard let command = queue.makeCommandBuffer(),
              let encoder = command.makeRenderCommandEncoder(descriptor:pass),
              let data = scene.quads.withUnsafeBytes({ raw in
                  device.makeBuffer(bytes: raw.baseAddress!, length: raw.count, options: .storageModeShared)
              }) else { return }
        var dims = RGBA(Float(g.size.width), Float(g.size.height), Float(g.strike), Float(texture.width)/Float(g.size.width))
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBuffer(data,offset:0,index:0)
        encoder.setVertexBytes(&dims,length:MemoryLayout<RGBA>.stride,index:1)
        encoder.setFragmentTexture(atlas,index:0)
        encoder.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:6,instanceCount:scene.quads.count)
        encoder.endEncoding()
        if let drawable { command.present(drawable) }
        command.commit()
        if drawable == nil { command.waitUntilCompleted() }
    }

    func capture(_ scene: Scene, scale: CGFloat = 2) -> NSImage? {
        let size = scene.geometry.size
        let w = Int(size.width * scale), h = Int(size.height * scale)
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:w,height:h,mipmapped:false)
        desc.storageMode = .shared
        desc.usage = [.renderTarget]
        guard w>0, h>0, let texture = device.makeTexture(descriptor:desc) else { return nil }
        render(scene,into:texture)
        var bytes = Data(count:w*h*4)
        bytes.withUnsafeMutableBytes { raw in
            texture.getBytes(raw.baseAddress!,bytesPerRow:w*4,from:MTLRegionMake2D(0,0,w,h),mipmapLevel:0)
        }
        guard let provider = CGDataProvider(data:bytes as CFData),
              let image = CGImage(width:w,height:h,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:w*4,
                                  space:CGColorSpace(name:CGColorSpace.sRGB)!,
                                  bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                                  provider:provider,decode:nil,shouldInterpolate:true,intent:.defaultIntent) else { return nil }
        return NSImage(cgImage:image,size:size)
    }
}
