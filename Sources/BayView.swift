import SwiftUI

/// A static coastal landscape drawn in view coordinates. Only the palette changes with time.
struct BayView: View {
    let scene: String

    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            let night = scene == "night", dusk = scene == "evening"
            let unit = min(w / 900, h / 650)
            let horizon = h * 0.58
            func color(_ day: Int, _ sunset: Int, _ dark: Int) -> Color {
                let v = night ? dark : (dusk ? sunset : day)
                return Color(red: Double(v >> 16) / 255, green: Double((v >> 8) & 255) / 255, blue: Double(v & 255) / 255)
            }
            let sky = color(0x64b8ed, 0x716ba3, 0x101936)
            let air = color(0xb3e3fa, 0xf89b83, 0x324b83)
            let mist = color(0xfff7dc, 0xffdc99, 0x879ad0)
            let water = color(0x358ebc, 0x715985, 0x162950)
            let shore = color(0x285b73, 0x453d68, 0x0e1b3a)
            let light = color(0xfffcdf, 0xffde8c, 0xffedbf)
            let sun = CGPoint(x: w * 0.204, y: h * (dusk ? 0.425 : 0.264))
            func band(_ top: CGFloat, _ bottom: CGFloat, _ colors: [Color]) {
                context.fill(Path(CGRect(x: 0, y: top, width: w, height: bottom-top)),
                             with: .linearGradient(Gradient(colors: colors), startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: bottom)))
            }
            func disc(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ tint: Color) {
                context.fill(Path(ellipseIn: CGRect(x: x-r, y: y-r, width: 2*r, height: 2*r)), with: .color(tint))
            }
            func glow(_ center: CGPoint, _ radius: CGFloat, _ tint: Color) {
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(
                    Gradient(colors: [tint, tint.opacity(0)]), center: center, startRadius: 0, endRadius: radius))
            }
            func polygon(_ pts: [CGPoint], _ tint: Color) {
                var path = Path()
                path.addLines(pts)
                path.closeSubpath()
                context.fill(path, with: .color(tint))
            }
            // Stable positions keep stars and reflections still as the view updates.
            var seed: UInt32 = 237
            func random() -> CGFloat {
                seed = 1664525 &* seed &+ 1013904223
                return CGFloat(seed) / CGFloat(UInt32.max)
            }
            band(0, horizon+1, [sky, air, mist])
            if night {
                for _ in 0..<125 {
                    disc(random()*w, random()*horizon*0.83, (0.45+random())*unit, .white.opacity(0.24+0.67*random()))
                }
            }
            glow(sun, (night ? 113 : 225)*unit, light.opacity(night ? 0.28 : 0.78))
            let radius = (night ? 26.0 : 36.0) * unit
            disc(sun.x, sun.y, radius, light)
            if !night {
                for (x,y,r) in [(0.03,0.31,1.1),(0.72,0.29,0.78),(0.94,0.22,1.12),(0.37,0.43,0.62)] {
                    var cloud = Path()
                    let a = w*x, b = h*y, u = r*unit
                    cloud.move(to: CGPoint(x: a-110*u, y: b))
                    for (dx,dy,rad) in [(-62,2,22),(-24,8,30),(6,10,43),(47,4,24),(76,2,14)] {
                        cloud.addArc(center: CGPoint(x: a+CGFloat(dx)*u, y: b-CGFloat(dy)*u), radius: CGFloat(rad)*u,
                                     startAngle: .degrees(180), endAngle: .zero, clockwise: false)
                    }
                    cloud.addLine(to: CGPoint(x: a+121*u,y: b+3*u))
                    cloud.closeSubpath()
                    context.fill(cloud, with: .linearGradient(Gradient(colors: [.white.opacity(dusk ? 0.26:0.74),mist.opacity(0.06)]),
                        startPoint: CGPoint(x:a,y:b-50*u), endPoint: CGPoint(x:a,y:b+4*u)))
                }
            }
            for layer in 0...2 {
                var ridge = [CGPoint(x: 0, y: horizon)]
                for i in 0...220 {
                    let t = CGFloat(i)/220
                    let a = 0.08 + 0.064*cos(7*t+CGFloat(layer)) + 0.025*sin(23*t+CGFloat(layer)*5)
                    let b = 0.012*sin(51*t) + 0.004*random()
                    let height = a+b-0.032*CGFloat(layer)
                    ridge.append(CGPoint(x:t*w,y:horizon-max(0,height)*h))
                }
                ridge.append(CGPoint(x:w,y:horizon))
                polygon(ridge, shore.opacity(0.16+Double(layer)*0.1))
            }
            band(horizon, h, [color(0x91d8e9,0xf7ac8f,0x5872a8), water, shore])
            for _ in 0..<380 {
                let t = random(), sparkle = random() < 0.33
                let x = sparkle ? sun.x + (random()-0.5)*(0.04+t*0.24)*w : random()*w
                let stripe = CGRect(x:x, y:horizon+t*(h-horizon), width:(3+random()*30)*unit, height:(0.6+1.35*t)*unit)
                context.fill(Path(roundedRect:stripe,cornerRadius:unit), with:.color(light.opacity((sparkle ? 0.62:0.19)*random())))
            }
            // Headlands and beacon on the right bank.
            polygon([.init(x:w,y:h*0.52),.init(x:w*0.88,y:h*0.55),.init(x:w*0.78,y:h*0.58),
                     .init(x:w*0.745,y:h*0.62),.init(x:w,y:h*0.625)],shore)
            let bx = w*0.844, by = h*0.565
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: bx+x*unit,y: by+y*unit) }
            func block(_ x: CGFloat,_ y: CGFloat,_ width: CGFloat,_ height: CGFloat,_ tint: Color) {
                context.fill(Path(CGRect(origin:point(x,y), size:CGSize(width:width*unit,height:height*unit))),with:.color(tint))
            }
            let wall = color(0xfff7e6,0xffdcb1,0x9eacd1)
            let tile = color(0xd36450,0xad484e,0x502f50)
            polygon([point(-13,0),point(-8,-63),point(8,-63),point(13,0)],wall)
            polygon([point(-11,-24),point(-10,-39),point(10,-39),point(11,-24)],tile)
            polygon([point(3,0),point(3,-63),point(8,-63),point(13,0)],shore.opacity(0.25))
            block(-3,-12,6,12,shore)
            block(-7,-77,14,16,shore)
            block(-5,-75,10,11,light)
            block(-13,-63,26,3,shore)
            polygon([point(-11,-77),point(0,-88),point(11,-77)],tile)
            block(11,-17,23,17,wall)
            polygon([point(8,-17),point(22,-28),point(37,-17)],tile)
            block(20,-12,6,8,light)
            if night || dusk { glow(point(0,-70), 38*unit, light.opacity(0.7)) }
            for side in [true,false] {
                let base = side ? 0.755 : 0.886
                let width = side ? 0.27 : 0.19
                var coast: [CGPoint] = []
                for i in 0...80 {
                    let t = CGFloat(i)/80
                    let x = w*(side ? t*width : 1-t*width), y = h*(base+0.19*t+0.018*sin(6*t))
                    coast.append(CGPoint(x:x,y:y))
                    let trunk = (26+random()*85)*(1.1-t)*unit
                    for j in 0...2 {
                        let mid = y - trunk*CGFloat(j)*0.22, half = trunk*(0.26-CGFloat(j)*0.045)
                        polygon([.init(x:x-half,y:mid+3),.init(x:x,y:mid-trunk*0.59),.init(x:x+half,y:mid+3)],shore)
                    }
                }
                coast += [.init(x:coast.last!.x,y:h),.init(x:coast.first!.x,y:h)]
                polygon(coast,shore)
            }
        }.accessibilityHidden(true)
    }
}
