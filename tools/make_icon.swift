//
//  make_icon.swift
//  OmniSwitch
//
//  Copyright (C) 2026 Orbit
//
//  This program is free software: you can redistribute it and/or modify
//  it under the terms of the GNU General Public License as published by
//  the Free Software Foundation, either version 3 of the License, or
//  (at your option) any later version.
//
//  This program is distributed in the hope that it will be useful,
//  but WITHOUT ANY WARRANTY; without even the implied warranty of
//  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
//  GNU General Public License for more details.
//
//  You should have received a copy of the GNU General Public License
//  along with this program.  If not, see <https://www.gnu.org/licenses/>.
//

// OmniSwitch 应用图标生成器(CoreGraphics 程序化绘制,无外部依赖)。
// 设计语言:macOS 26 Tahoe / Liquid Glass —— 连续圆角(squircle)瓷砖 + 同心玻璃窗口层叠卡片 + 高光与景深。
// 用法:swift tools/make_icon.swift <pixelSize> <outputPath.png>
//       不带参数 → 渲染 1024 预览到 /tmp/omniswitch_icon_preview.png

import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import Foundation

let REF: CGFloat = 1024   // 设计参考尺寸,所有坐标基于 1024,渲染时整体缩放

func cg(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: r/255, green: g/255, blue: b/255, alpha: a)
}

/// 连续圆角矩形(squircle 角):用超椭圆采样四角 + 直边连接,贴近 Apple 图标的平滑拐角。
func squircle(_ rect: CGRect, radius r0: CGFloat, n: CGFloat = 5, seg: Int = 48) -> CGPath {
    let r = min(r0, min(rect.width, rect.height) / 2)
    let minX = rect.minX, minY = rect.minY, maxX = rect.maxX, maxY = rect.maxY
    let e = 2 / n
    var pts: [CGPoint] = []
    func arc(cx: CGFloat, cy: CGFloat, sx: CGFloat, sy: CGFloat, xFirst: Bool) {
        for i in 0...seg {
            let t = CGFloat(i) / CGFloat(seg) * (.pi / 2)
            let c = pow(cos(t), e) * r
            let s = pow(sin(t), e) * r
            // xFirst=true: x 用 sin、y 用 cos(从“边的中点方向”起手),反之亦然
            let dx = xFirst ? s : c
            let dy = xFirst ? c : s
            pts.append(CGPoint(x: cx + sx * dx, y: cy + sy * dy))
        }
    }
    // 顺时针:右上 → 右下 → 左下 → 左上
    arc(cx: maxX - r, cy: minY + r, sx: 1, sy: -1, xFirst: true)   // (maxX-r,minY) → (maxX,minY+r)
    arc(cx: maxX - r, cy: maxY - r, sx: 1, sy: 1, xFirst: false)   // (maxX,maxY-r) → (maxX-r,maxY)
    arc(cx: minX + r, cy: maxY - r, sx: -1, sy: 1, xFirst: true)   // (minX+r,maxY) → (minX,maxY-r)
    arc(cx: minX + r, cy: minY + r, sx: -1, sy: -1, xFirst: false) // (minX,minY+r) → (minX+r,minY)
    let p = CGMutablePath()
    p.addLines(between: pts)
    p.closeSubpath()
    return p
}

func drawIcon(_ ctx: CGContext, px: CGFloat) {
    let s = px / REF
    // 顶左原点、y 向下(屏幕坐标系),便于布局
    ctx.translateBy(x: 0, y: px)
    ctx.scaleBy(x: s, y: -s)
    let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

    // ===== 瓷砖(macOS 网格:824/1024,留 100 边距给阴影)=====
    let tileRect = CGRect(x: 100, y: 100, width: 824, height: 824)
    let tileR: CGFloat = 188
    let tile = squircle(tileRect, radius: tileR)

    // 投影:整体瓷砖向下的柔和阴影
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -22), blur: 46, color: cg(20, 22, 60, 0.45))
    ctx.addPath(tile); ctx.setFillColor(cg(40, 60, 200)); ctx.fillPath()
    ctx.restoreGState()

    // 背景渐变(对角 TL→BR):亮蓝 → 靛 → 紫
    ctx.saveGState()
    ctx.addPath(tile); ctx.clip()
    let bg = CGGradient(colorsSpace: sRGB, colors: [
        cg(80, 150, 255), cg(99, 102, 241), cg(150, 60, 236)
    ] as CFArray, locations: [0, 0.52, 1])!
    ctx.drawLinearGradient(bg, start: CGPoint(x: 150, y: 170), end: CGPoint(x: 880, y: 900), options: [])

    // 顶左柔光(玻璃打光)
    let sheen = CGGradient(colorsSpace: sRGB, colors: [cg(255,255,255,0.55), cg(255,255,255,0)] as CFArray, locations: [0,1])!
    ctx.drawRadialGradient(sheen, startCenter: CGPoint(x: 330, y: 250), startRadius: 0,
                           endCenter: CGPoint(x: 330, y: 250), endRadius: 620, options: [])
    // 底部加深(增加体积感)
    let deepen = CGGradient(colorsSpace: sRGB, colors: [cg(20,10,60,0), cg(20,10,60,0.22)] as CFArray, locations: [0,1])!
    ctx.drawLinearGradient(deepen, start: CGPoint(x: 512, y: 560), end: CGPoint(x: 512, y: 924), options: [])
    ctx.restoreGState()

    // 顶部内高光描边(玻璃边缘)
    ctx.saveGState()
    ctx.addPath(squircle(tileRect.insetBy(dx: 3, dy: 3), radius: tileR - 3)); ctx.clip()
    let rim = CGGradient(colorsSpace: sRGB, colors: [cg(255,255,255,0.5), cg(255,255,255,0)] as CFArray, locations: [0,1])!
    ctx.setLineWidth(6)
    ctx.addPath(squircle(tileRect.insetBy(dx: 5, dy: 5), radius: tileR - 5))
    ctx.replacePathWithStrokedPath()
    ctx.clip()
    ctx.drawLinearGradient(rim, start: CGPoint(x: 512, y: 110), end: CGPoint(x: 512, y: 360), options: [])
    ctx.restoreGState()

    // ===== 层叠玻璃窗口卡片(回应 App 内多窗口 cascade:前卡在左上,余卡向右下退叠)=====
    // 分级细节:大尺寸(≥128px)full 细节(交通灯/内容线/键帽箭头);小尺寸只留干净的双窗 + 键帽,保证 16/32 可读。
    let detailed = px >= 128
    let cardW: CGFloat = 462, cardH: CGFloat = 350, cardR: CGFloat = 72
    // 从最后(最右下、最淡)到最前(最左上、最亮)
    let cardsAll: [(CGRect, CGFloat)] = [
        (CGRect(x: 336, y: 380, width: cardW, height: cardH), 0.42),
        (CGRect(x: 286, y: 334, width: cardW, height: cardH), 0.64),
        (CGRect(x: 236, y: 288, width: cardW, height: cardH), 1.0),
    ]
    // 小尺寸用两张卡(更干净);为视觉居中,整体略右下移
    let cardsSmall: [(CGRect, CGFloat)] = [
        (CGRect(x: 326, y: 360, width: cardW, height: cardH), 0.55),
        (CGRect(x: 262, y: 300, width: cardW, height: cardH), 1.0),
    ]
    let cards = detailed ? cardsAll : cardsSmall

    func drawCard(_ rect: CGRect, front: Bool, alpha: CGFloat) {
        let path = squircle(rect, radius: cardR)
        // 卡片投影
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -11), blur: 30, color: cg(15, 18, 55, front ? 0.42 : 0.32))
        ctx.addPath(path); ctx.setFillColor(cg(255,255,255, front ? 0.97 : alpha)); ctx.fillPath()
        ctx.restoreGState()

        // 玻璃质感:白色竖向渐变叠层
        ctx.saveGState()
        ctx.addPath(path); ctx.clip()
        if front {
            let glass = CGGradient(colorsSpace: sRGB, colors: [cg(255,255,255,0.99), cg(236,240,252,0.93)] as CFArray, locations: [0,1])!
            ctx.drawLinearGradient(glass, start: CGPoint(x: rect.minX, y: rect.minY), end: CGPoint(x: rect.minX, y: rect.maxY), options: [])
        } else {
            let glass = CGGradient(colorsSpace: sRGB, colors: [cg(255,255,255, alpha + 0.18), cg(255,255,255, alpha)] as CFArray, locations: [0,1])!
            ctx.drawLinearGradient(glass, start: CGPoint(x: rect.minX, y: rect.minY), end: CGPoint(x: rect.minX, y: rect.maxY), options: [])
        }
        ctx.restoreGState()

        // 玻璃描边:让后方卡片边缘从背景里分离出来
        ctx.addPath(path)
        ctx.setStrokeColor(cg(255,255,255, front ? 0.0 : 0.55)); ctx.setLineWidth(2)
        ctx.strokePath()

        // 顶部高光边
        ctx.saveGState()
        ctx.addPath(path); ctx.clip()
        ctx.setStrokeColor(cg(255,255,255, front ? 0.95 : 0.6)); ctx.setLineWidth(3)
        ctx.move(to: CGPoint(x: rect.minX + cardR*0.5, y: rect.minY + 2))
        ctx.addLine(to: CGPoint(x: rect.maxX - cardR*0.5, y: rect.minY + 2))
        ctx.strokePath()
        ctx.restoreGState()

        if front {
            if detailed {
                // 标题栏 + 三个交通灯
                let barH: CGFloat = 84
                let dotY = rect.minY + barH/2
                let cols = [cg(255,95,86), cg(255,189,46), cg(40,201,64)]
                for (i, c) in cols.enumerated() {
                    let cx = rect.minX + 44 + CGFloat(i) * 46
                    ctx.setFillColor(c)
                    ctx.fillEllipse(in: CGRect(x: cx, y: dotY - 14, width: 28, height: 28))
                }
                // 标题栏底分隔线
                ctx.setStrokeColor(cg(60,70,100,0.14)); ctx.setLineWidth(2)
                ctx.move(to: CGPoint(x: rect.minX, y: rect.minY + barH))
                ctx.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + barH))
                ctx.strokePath()
                // 内容暗示:两条浅色线
                let lx = rect.minX + 44
                ctx.setFillColor(cg(96, 110, 150, 0.42))
                ctx.addPath(squircle(CGRect(x: lx, y: rect.minY + barH + 52, width: 272, height: 24), radius: 12)); ctx.fillPath()
                ctx.setFillColor(cg(96, 110, 150, 0.28))
                ctx.addPath(squircle(CGRect(x: lx, y: rect.minY + barH + 102, width: 200, height: 24), radius: 12)); ctx.fillPath()
            }

            // 强调键帽(品牌点睛:右下角圆角“按键”,呼应键盘驱动 + 含一个“切换”上箭头)
            let keySize: CGFloat = detailed ? 118 : 150
            let keyInset: CGFloat = detailed ? 34 : 40
            let keyRect = CGRect(x: rect.maxX - keySize - keyInset, y: rect.maxY - keySize - keyInset, width: keySize, height: keySize)
            let keyPath = squircle(keyRect, radius: keySize * 0.26)
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -7), blur: 16, color: cg(40,60,200,0.5))
            ctx.addPath(keyPath); ctx.setFillColor(cg(90,120,240)); ctx.fillPath()
            ctx.restoreGState()
            ctx.saveGState()
            ctx.addPath(keyPath); ctx.clip()
            let keyGrad = CGGradient(colorsSpace: sRGB, colors: [cg(99,165,255), cg(124,82,242)] as CFArray, locations: [0,1])!
            ctx.drawLinearGradient(keyGrad, start: CGPoint(x: keyRect.minX, y: keyRect.minY), end: CGPoint(x: keyRect.maxX, y: keyRect.maxY), options: [])
            let kh = CGGradient(colorsSpace: sRGB, colors: [cg(255,255,255,0.6), cg(255,255,255,0)] as CFArray, locations: [0,1])!
            ctx.drawLinearGradient(kh, start: CGPoint(x: keyRect.minX, y: keyRect.minY), end: CGPoint(x: keyRect.minX, y: keyRect.midY), options: [])
            ctx.restoreGState()
            // 键帽边缘细高光
            ctx.addPath(keyPath); ctx.setStrokeColor(cg(255,255,255,0.35)); ctx.setLineWidth(2); ctx.strokePath()
            // 键帽内的“向上切换”箭头(白色),尺寸随键帽缩放
            let cxk = keyRect.midX, cyk = keyRect.midY
            let a = keySize * 0.205   // 箭头臂展
            ctx.setStrokeColor(cg(255,255,255,0.96))
            ctx.setLineWidth(keySize * 0.093); ctx.setLineCap(.round); ctx.setLineJoin(.round)
            ctx.move(to: CGPoint(x: cxk - a, y: cyk + a*0.30))
            ctx.addLine(to: CGPoint(x: cxk, y: cyk - a*0.95))
            ctx.addLine(to: CGPoint(x: cxk + a, y: cyk + a*0.30))
            ctx.strokePath()
            ctx.move(to: CGPoint(x: cxk, y: cyk - a*0.85))
            ctx.addLine(to: CGPoint(x: cxk, y: cyk + a*1.05))
            ctx.strokePath()
        }
    }

    for (i, c) in cards.enumerated() {
        drawCard(c.0, front: i == cards.count - 1, alpha: c.1)
    }
}

func render(px: Int, to path: String) {
    let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                              space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        FileHandle.standardError.write("ctx fail\n".data(using: .utf8)!); exit(1)
    }
    ctx.interpolationQuality = .high
    ctx.setAllowsAntialiasing(true)
    drawIcon(ctx, px: CGFloat(px))
    guard let img = ctx.makeImage() else { exit(1) }
    let url = URL(fileURLWithPath: path)
    guard let dst = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { exit(1) }
    CGImageDestinationAddImage(dst, img, nil)
    CGImageDestinationFinalize(dst)
}

let args = CommandLine.arguments
if args.count >= 3, let sz = Int(args[1]) {
    render(px: sz, to: args[2])
} else {
    render(px: 1024, to: "/tmp/omniswitch_icon_preview.png")
    print("preview → /tmp/omniswitch_icon_preview.png")
}
