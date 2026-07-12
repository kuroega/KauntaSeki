//
//  TestImages.swift
//  KauntaSekiTests
//
//  单元测试用的合成 CGImage 工具：按像素生成 / 读取位图。
//

import CoreGraphics
import Foundation

/// 合成位图工具
///
/// 与被测代码（`MenuBarItemCapturer` / `BackgroundLuminanceSampler`）保持同一像素格式：
/// DeviceRGB + premultipliedLast（内存序 R,G,B,A，预乘 alpha）。
enum TestImages {

    /// 逐像素生成一张位图。
    /// - Parameter painter: 输入 (x, y)（x 向右、y 与内存行号一致），返回**非预乘**的 RGBA 分量。
    static func make(
        width: Int,
        height: Int,
        painter: (_ x: Int, _ y: Int) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8)
    ) -> CGImage {
        let bytesPerPixel = 4
        let bytesPerRow = bytesPerPixel * width
        var pixels = [UInt8](repeating: 0, count: bytesPerRow * height)

        for y in 0..<height {
            for x in 0..<width {
                let (r, g, b, a) = painter(x, y)
                let i = y * bytesPerRow + x * bytesPerPixel
                // 预乘 alpha（与 premultipliedLast 格式一致）
                pixels[i] = UInt8(Int(r) * Int(a) / 255)
                pixels[i + 1] = UInt8(Int(g) * Int(a) / 255)
                pixels[i + 2] = UInt8(Int(b) * Int(a) / 255)
                pixels[i + 3] = a
            }
        }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let image = pixels.withUnsafeMutableBytes { raw -> CGImage? in
            guard let context = CGContext(
                data: raw.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return nil }
            return context.makeImage() // makeImage 会复制位图，返回后 pixels 释放也安全
        }
        guard let image else {
            fatalError("测试位图生成失败（\(width)×\(height)）")
        }
        return image
    }

    /// 生成纯色不透明位图
    static func solid(width: Int, height: Int, r: UInt8, g: UInt8, b: UInt8) -> CGImage {
        make(width: width, height: height) { _, _ in (r, g, b, 255) }
    }

    /// 读取位图中某个像素的**非预乘** RGBA 分量（把图绘制到已知格式的上下文后读取）
    static func pixel(in image: CGImage, x: Int, y: Int) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
        let width = image.width
        let height = image.height
        precondition(x < width && y < height, "像素坐标越界")

        let bytesPerPixel = 4
        let bytesPerRow = bytesPerPixel * width
        var pixels = [UInt8](repeating: 0, count: bytesPerRow * height)

        pixels.withUnsafeMutableBytes { raw in
            guard let context = CGContext(
                data: raw.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }

        let i = y * bytesPerRow + x * bytesPerPixel
        let a = pixels[i + 3]
        guard a > 0 else { return (0, 0, 0, 0) }
        // 去预乘还原真实色
        let r = UInt8(min(255, Int(pixels[i]) * 255 / Int(a)))
        let g = UInt8(min(255, Int(pixels[i + 1]) * 255 / Int(a)))
        let b = UInt8(min(255, Int(pixels[i + 2]) * 255 / Int(a)))
        return (r, g, b, a)
    }
}
