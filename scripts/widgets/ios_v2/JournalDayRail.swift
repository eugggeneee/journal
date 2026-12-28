import SwiftUI

private struct RailRGB {
    let r,g,b: Double
    init(_ rgb:UInt32) { r=Double((rgb>>16)&255)/255;g=Double((rgb>>8)&255)/255;b=Double(rgb&255)/255 }
    init(_ r:Double,_ g:Double,_ b:Double){self.r=r;self.g=g;self.b=b}
    var color:Color {Color(red:r,green:g,blue:b)}
    func mix(_ other:Self,_ t:Double)->Self {Self(r+(other.r-r)*t,g+(other.g-g)*t,b+(other.b-b)*t)}
    var lum:Double {
        func linear(_ s:Double)->Double{s<=0.04045 ? s/12.92:pow((s+0.055)/1.055,2.4)}
        return 0.2126*linear(r)+0.7152*linear(g)+0.0722*linear(b)
    }
}
private struct RailPalette {
    let bg,fg,pauseBG,pauseFG:RailRGB
    let fill:RailRGB
    init(_ appearance:JournalAppearance) {
        switch appearance {
        case .dark: (bg,fg,pauseBG,pauseFG)=(RailRGB(0x374379),RailRGB(0xDDE1FF),RailRGB(0x5C3D56),RailRGB(0xFFD7F3))
        case .light: (bg,fg,pauseBG,pauseFG)=(RailRGB(0xCCD4F6),RailRGB(0x374379),RailRGB(0xFFD7F3),RailRGB(0x5C3D56))
        default: let pair=appearance.rgb
            (bg,fg,pauseBG,pauseFG)=(RailRGB(pair.0),RailRGB(pair.1),RailRGB(pair.0).mix(RailRGB(pair.1),0.15),RailRGB(pair.1))
        }
        var lo=0.0,hi=0.38
        for _ in 0..<9 {
            let t=(lo+hi)/2, v=bg.mix(fg,t).lum
            if (max(fg.lum,v)+0.05)/(min(fg.lum,v)+0.05)>=4.5{lo=t}else{hi=t}
        };fill=bg.mix(fg,lo)
    }
}
struct JournalDayRail: View {
    let parts:[JournalDaySegment], date:Int64, ink:Color, paper:Color
    var compact=true, monochrome=false
    var appearance:JournalAppearance = .dark
    var body: some View {
        GeometryReader { g in
            let palette=RailPalette(appearance)
            let layout = JournalDaySegment.geometry(parts,width:g.size.width,at:date)
            HStack(alignment:.center,spacing:layout.gap) {
                ForEach(Array(parts.enumerated()),id:\.offset) { i,p in
                    let active = layout.active == i, pause = p.number == nil, done = date>=p.end
                    let w=layout.widths[i]
                    let h=(pause ? (compact ? 13.0:16.0):(compact ? 23.0:28.0))+(active ? 5.0:0)
                    let rad: (Double,Double)->CGFloat = { a,b in min(w/2,active ? b:a) }
                    let radii = RectangleCornerRadii(topLeading:rad(pause ? 5:(i==0 ? 16:11),pause ? 7:16),
                        bottomLeading:rad(pause ? 9:(i==0 ? 16:11),pause ? 11:9),
                        bottomTrailing:rad(pause ? 5:(i==parts.count-1 ? 16:6),pause ? 7:13),
                        topTrailing:rad(pause ? 9:(i==parts.count-1 ? 16:6),pause ? 11:9))
                    let shape=UnevenRoundedRectangle(cornerRadii:radii,style:.circular)
                    let breakColor=palette.bg.mix(palette.pauseBG,0.74)
                    let base=done ? palette.bg.mix(palette.fill,0.84) : pause ? breakColor : palette.bg.mix(palette.fill,0.53)
                    let fill=pause ? breakColor.mix(palette.pauseFG,0.25):palette.fill
                    let ring=pause ? palette.pauseBG.mix(palette.fg,0.45):palette.fg
                    ZStack {
                        shape.fill(monochrome ? ink.opacity(done ? 0.16:pause ? 0.12:0.07):base.color)
                        if active {
                            let fraction=max(0.0,min(1.0,Double(date-p.start)/Double(p.end-p.start)))
                            // Keep the approved filled capsule geometry. In
                            // accented rendering both groups can be white,
                            // so bound the progress alpha instead of obscuring
                            // the label with a bright slab or adding a new bar.
                            Rectangle().fill(monochrome ? ink.opacity(0.16):fill.color)
                                .frame(width:w*fraction).frame(maxWidth:.infinity,alignment:.leading).clipShape(shape)
                            shape.strokeBorder((monochrome ? ink:ring.color).opacity(0.82),lineWidth:1.3)
                        }
                        if let n=p.number {
                            Text(String(n)).font(.custom("RobotoFlex-Regular",size:compact ? 10:12,relativeTo:.caption2).weight(.bold))
                                .foregroundStyle(monochrome ? ink:palette.fg.color).lineLimit(1).minimumScaleFactor(0.75)
                        } else if w >= 5 { Circle().fill(monochrome ? ink:palette.pauseFG.mix(palette.fg,done ? 0.36:0).color).frame(width:min(3,w*0.4),height:min(3,w*0.4)) }
                        if let x=p.recessStart,let y=p.recessEnd,w>=12 {
                            let on = x<=date && date<y
                            let inner=min(w-4,min(19.0,max(5.0,Double(y-x)/Double(p.end-p.start)*w))+(on ? 3:0))
                            let cx=max(5.5,min(w-5.5,Double(x+(y-x)/2-p.start)/Double(p.end-p.start)*w))
                            let tint=on ? palette.pauseBG.mix(palette.fg,0.31):base.mix(palette.pauseBG,0.79)
                            Capsule().fill(monochrome ? ink.opacity(on ? 1:0.52):tint.color).frame(width:inner,height:on ? 3.6:2.5)
                                .position(x:cx,y:h-3.8)
                        }
                    }.frame(width:w,height:h)
                }
            }.frame(maxHeight:.infinity,alignment:.center)
        }.frame(height:compact ? 28:33).accessibilityElement(children:.ignore)
         .accessibilityLabel("Ход дня").accessibilityValue(parts.map { p in
            p.label + (p.covers(date) ? ", сейчас" : p.end<=date ? ", уже в прошлом":"")
         }.joined(separator:"; "))
    }
}
