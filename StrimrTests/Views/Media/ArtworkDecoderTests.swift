import CoreGraphics
import Foundation
import ImageIO
@testable import Strimr
import Testing
import UniformTypeIdentifiers

struct ArtworkDecoderTests {
    private func jpeg(width: Int, height: Int) throws -> Data {
        let context = try #require(CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue,
        ))
        let image = try #require(context.makeImage())
        let data = NSMutableData()
        let destination = try #require(
            CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil),
        )
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    @Test func `a poster is decoded at the pixel size of its card`() throws {
        let image = try #require(ArtworkDecoder.cgImage(
            from: jpeg(width: 720, height: 1080),
            filling: ArtworkPixelSize(width: 454, height: 681),
        ))

        #expect(image.width == 454)
        #expect(image.height == 681)
    }

    @Test func `artwork of another shape still covers the card`() throws {
        let image = try #require(ArtworkDecoder.cgImage(
            from: jpeg(width: 1280, height: 720),
            filling: ArtworkPixelSize(width: 454, height: 681),
        ))

        #expect(image.height == 681)
        #expect(image.width >= 454)
    }

    @Test func `artwork smaller than the card is not scaled up`() throws {
        let image = try #require(ArtworkDecoder.cgImage(
            from: jpeg(width: 300, height: 450),
            filling: ArtworkPixelSize(width: 454, height: 681),
        ))

        #expect(image.width == 300)
        #expect(image.height == 450)
    }

    @Test func `artwork without a target keeps its size`() throws {
        let image = try #require(ArtworkDecoder.cgImage(from: jpeg(width: 720, height: 1080), filling: nil))

        #expect(image.width == 720)
        #expect(image.height == 1080)
    }
}
