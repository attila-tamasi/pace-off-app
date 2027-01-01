// frame-screenshots.swift
// Puts a caption over a simulator screenshot, on the brand's night blue, at the
// screenshot's own size: the App Store takes only exact sizes, without an
// alpha channel. Runs on a Mac.
//
// usage: swift scripts/frame-screenshots.swift <in.png> <out.png> <caption>

import AppKit

let arguments = CommandLine.arguments
guard arguments.count == 4,
      let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: arguments[1]) as CFURL, nil),
      let shot = CGImageSourceCreateImageAtIndex(source, 0, nil)
else {
    FileHandle.standardError.write(Data("usage: frame-screenshots <in.png> <out.png> <caption>\n".utf8))
    exit(1)
}

let width = CGFloat(shot.width), height = CGFloat(shot.height)
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let context = CGContext(data: nil, width: shot.width, height: shot.height, bitsPerComponent: 8, bytesPerRow: 0,
                        space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
context.interpolationQuality = .high

// `BrandPalette`'s hero gradient: dusk, indigo, navy.
func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [red, green, blue, alpha])!
}
let gradient = CGGradient(colorsSpace: space, colors: [
    color(0.16, 0.20, 0.43), color(0.09, 0.13, 0.32), color(0.004, 0.035, 0.165)
] as CFArray, locations: [0, 0.5, 1])!
context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: height), end: CGPoint(x: width, y: 0), options: [])

// The screen, whole, near the bottom.
let margin = width * 0.045
let captionHeight = height * 0.165
let screenHeight = height - captionHeight - margin
let screenWidth = screenHeight * width / height
let screen = CGRect(x: (width - screenWidth) / 2, y: margin, width: screenWidth, height: screenHeight)
let isPhone = height / width > 1.8
let radius = screenWidth * (isPhone ? 0.125 : 0.03)
let outline = CGPath(roundedRect: screen, cornerWidth: radius, cornerHeight: radius, transform: nil)

context.saveGState()
context.setShadow(offset: CGSize(width: 0, height: -height * 0.006), blur: height * 0.02, color: color(0, 0.03, 0.2, 0.5))
context.addPath(outline)
context.setFillColor(color(0, 0, 0))
context.fillPath()
context.restoreGState()

context.saveGState()
context.addPath(outline)
context.clip()
context.draw(shot, in: screen)
context.restoreGState()

// The caption, as large as two lines (one on iPad) allow.
NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
let paragraph = NSMutableParagraphStyle()
paragraph.alignment = .center
paragraph.lineHeightMultiple = 0.95
func caption(size: CGFloat) -> NSAttributedString {
    let system = NSFont.systemFont(ofSize: size, weight: .heavy)
    let font = system.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? system
    return NSAttributedString(string: arguments[3],
                              attributes: [.font: font, .foregroundColor: NSColor.white, .paragraphStyle: paragraph])
}
let area = CGSize(width: width * 0.86, height: captionHeight * 0.74)
var size = width * (isPhone ? 0.092 : 0.062)
var text = caption(size: size)
func bounds() -> CGRect {
    text.boundingRect(with: CGSize(width: area.width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin])
}
while bounds().height > area.height {
    size *= 0.97
    text = caption(size: size)
}
let used = bounds().height
text.draw(with: CGRect(x: (width - area.width) / 2, y: height - captionHeight / 2 - used / 2 - height * 0.006,
                       width: area.width, height: used),
          options: [.usesLineFragmentOrigin])

let framed = context.makeImage()!
let destination = CGImageDestinationCreateWithURL(URL(fileURLWithPath: arguments[2]) as CFURL, "public.png" as CFString, 1, nil)!
CGImageDestinationAddImage(destination, framed, nil)
guard CGImageDestinationFinalize(destination) else { exit(1) }
