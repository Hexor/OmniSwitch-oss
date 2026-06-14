//
//  make_menubar_icon.swift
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

import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// 用法: swift make_menubar_icon.swift <out.pdf> [preview.png]
// 生成 OmniSwitch 菜单栏模板图标:3列×2行 窗口网格 + 底部速贴横线,纯黑+alpha(template image)。
// 系统会自动按明暗/vibrancy 反色,故只画黑色形状、背景透明。设计基准 18pt,输出矢量 PDF。

let args = CommandLine.arguments
guard args.count >= 2 else {
    FileHandle.standardError.write(Data("usage: make_menubar_icon.swift <out.pdf> [preview.png]\n".utf8))
    exit(1)
}
let pdfPath = args[1]
let pngPath: String? = args.count >= 3 ? args[2] : nil

let base: CGFloat = 18  // 设计基准边长(pt)

// 把图标画进给定 context。side = 画布边长,内部按 18pt 基准等比放大。
func draw(into ctx: CGContext, side: CGFloat) {
    let u = side / base
    ctx.setFillColor(CGColor(gray: 0, alpha: 1))
    func rr(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) {
        let rect = CGRect(x: x * u, y: y * u, width: w * u, height: h * u)
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: r * u, cornerHeight: r * u, transform: nil))
        ctx.fillPath()
    }
    // 3列×2行 窗口网格(呼应 App 网格切换器);坐标系原点左下
    let cardW: CGFloat = 3.6, cardH: CGFloat = 3.6, gap: CGFloat = 1.4, marginX: CGFloat = 2.2
    let topY: CGFloat = 15
    for row in 0..<2 {
        for col in 0..<3 {
            let x = marginX + CGFloat(col) * (cardW + gap)
            let y = topY - cardH - CGFloat(row) * (cardH + gap)
            rr(x, y, cardW, cardH, 0.9)
        }
    }
    // 底部速贴横线(呼应剪贴板/速贴区)
    rr(4.5, 3, 9, 1.4, 0.7)
}

// ---- 矢量 PDF(供 imageset 模板,无限缩放清晰) ----
var box = CGRect(x: 0, y: 0, width: base, height: base)
guard let pdf = CGContext(URL(fileURLWithPath: pdfPath) as CFURL, mediaBox: &box, nil) else {
    fatalError("无法创建 PDF context")
}
pdf.beginPDFPage(nil)
draw(into: pdf, side: base)
pdf.endPDFPage()
pdf.closePDF()
print("PDF  → \(pdfPath)")

// ---- 放大预览 PNG(仅供肉眼检查构图,白底黑图;非项目资源) ----
if let pngPath {
    let px = 180
    guard let bmp = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8,
                              bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        fatalError("无法创建位图 context")
    }
    bmp.setFillColor(CGColor(gray: 1, alpha: 1))
    bmp.fill(CGRect(x: 0, y: 0, width: px, height: px))
    draw(into: bmp, side: CGFloat(px))
    guard let img = bmp.makeImage(),
          let dst = CGImageDestinationCreateWithURL(URL(fileURLWithPath: pngPath) as CFURL,
                                                    UTType.png.identifier as CFString, 1, nil) else {
        fatalError("无法写 PNG")
    }
    CGImageDestinationAddImage(dst, img, nil)
    CGImageDestinationFinalize(dst)
    print("PNG  → \(pngPath)")
}
