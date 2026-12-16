//
//  KlipyClientClipTests.swift
//  KlipySDK
//
//  Created by Cortland Walker on 11/23/25.
//

import XCTest
@testable import KlipyCore

/// Integration-style tests for the Clip-specific convenience
final class KlipyClientClipTests: XCTestCase {

    func testSearchClipsReturnsPage() async throws {
        let client = try KlipyIntegrationTestSupport.makeLiveClient()

        // When
        let page = try await client.searchClips(
            query: "funny",
            page: 1,
            perPage: 5,
            locale: "en-US",
        )
        
        // Then
        XCTAssertEqual(page.currentPage, 1)
        XCTAssertLessThanOrEqual(page.data.count, 5)
    }
    
    func testTrendingClipsReturnsPage() async throws {
        let client = try KlipyIntegrationTestSupport.makeLiveClient()

        // When
        let page = try await client.trendingClips(
            page: 1,
            perPage: 5,
            locale: "en-US",
        )
        
        // Then
        XCTAssertEqual(page.currentPage, 1)
        XCTAssertLessThanOrEqual(page.data.count, 5)
    }
    
    func testClipFetchesItemBySlugFromTrending() async throws {
        let client = try KlipyIntegrationTestSupport.makeLiveClient()

        let trending = try await client.trendingClips(
            page: 1,
            perPage: 1,
            locale: "en-US",
        )
        
        guard let first = trending.data.first else {
            XCTFail("No trending clips returned – cannot test clip(slug:)")
            return
        }
        
        // When
        let fetched = try await client.clip(slug: first.slug)
        
        // Then
        XCTAssertEqual(fetched.slug, first.slug)
        XCTAssertEqual(fetched.id, first.id)
    }
    
    func testClipCategoriesNotEmpty() async throws {
        let client = try KlipyIntegrationTestSupport.makeLiveClient()

        // When
        let categories = try await client.clipCategories()
        
        // Then
        XCTAssertFalse(categories.isEmpty, "Expected at least one clip category")
    }

    func testInternalClipFieldsPreserveWireValuesAndResolveAssets() throws {
        let data = Data(#"""
        {
          "id": 123,
          "slug": "example-clip",
          "type": "clip",
          "file": {
            "url": "https://example.com/clip.mp4",
            "thumbnail_url": "https://example.com/clip-thumbnail.gif",
            "thumbnail_url_webp": "https://example.com/clip-thumbnail.webp"
          },
          "file_meta": {
            "mp4": {"width": 640, "height": 360},
            "gif": {"width": 320, "height": 180},
            "webp": {"width": 320, "height": 180}
          }
        }
        """#.utf8)
        let clip = try JSONDecoder().decode(KlipyMedia.self, from: data)
        let file = try XCTUnwrap(clip.file)

        XCTAssertEqual(file.url?.absoluteString, "https://example.com/clip.mp4")
        XCTAssertEqual(file.thumbnailURL?.absoluteString, "https://example.com/clip-thumbnail.gif")
        XCTAssertEqual(file.thumbnailURLWebP?.absoluteString, "https://example.com/clip-thumbnail.webp")
        XCTAssertNil(file.mp4)
        XCTAssertNil(file.gif)
        XCTAssertNil(file.webp)
        XCTAssertEqual(clip.mp4URL, file.url)
        XCTAssertEqual(clip.previewURL, file.thumbnailURLWebP)
        XCTAssertEqual(clip.webpURL, file.thumbnailURLWebP)
        XCTAssertEqual(clip.gifURL, file.thumbnailURL)
        XCTAssertEqual(clip.fileMeta?.mp4?.width, 640)
        XCTAssertEqual(clip.fileMeta?.mp4?.height, 360)
        XCTAssertEqual(clip.fileMeta?.gif?.width, 320)
        XCTAssertEqual(clip.fileMeta?.gif?.height, 180)
        XCTAssertEqual(clip.fileMeta?.webp?.width, 320)
        XCTAssertEqual(clip.fileMeta?.webp?.height, 180)

        let encoded = try JSONEncoder().encode(file)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        XCTAssertEqual(object["url"] as? String, file.url?.absoluteString)
        XCTAssertEqual(object["thumbnail_url"] as? String, file.thumbnailURL?.absoluteString)
        XCTAssertEqual(object["thumbnail_url_webp"] as? String, file.thumbnailURLWebP?.absoluteString)
        XCTAssertNil(object["mp4"])
        XCTAssertNil(object["gif"])
        XCTAssertNil(object["webp"])
        XCTAssertEqual(try JSONDecoder().decode(KlipyMediaFile.self, from: encoded), file)
    }

    func testClipThumbnailPrecedesVideoPreviewWithoutBeingTreatedAsAGIF() {
        let video = URL(string: "https://example.com/clip.mp4")!
        let thumbnail = URL(string: "https://example.com/clip-thumbnail")!
        let clip = KlipyMedia(
            id: "clip", slug: "clip", type: .clip,
            file: KlipyMediaFile(mp4: video, url: video, thumbnailURL: thumbnail)
        )

        XCTAssertEqual(clip.previewURL, thumbnail)
        XCTAssertEqual(clip.mp4URL, video)
        XCTAssertNil(clip.gifURL)
        XCTAssertNil(clip.webpURL)
    }

    func testFlatClipAndBucketedMediaAssetsKeepTheirExistingSelection() throws {
        let flatData = Data(#"""
        {
          "slug": "flat-clip",
          "type": "clip",
          "file": {
            "mp4": "https://example.com/flat.mp4",
            "gif": "https://example.com/flat.gif",
            "webp": "https://example.com/flat.webp",
            "url": "https://example.com/clip.mp4",
            "thumbnail_url_webp": "https://example.com/clip-thumbnail.webp"
          }
        }
        """#.utf8)
        let flatClip = try JSONDecoder().decode(KlipyMedia.self, from: flatData)
        XCTAssertEqual(flatClip.mp4URL?.absoluteString, "https://example.com/flat.mp4")
        XCTAssertEqual(flatClip.gifURL?.absoluteString, "https://example.com/flat.gif")
        XCTAssertEqual(flatClip.webpURL?.absoluteString, "https://example.com/flat.webp")
        XCTAssertEqual(flatClip.previewURL, flatClip.webpURL)

        let bucketData = Data(#"""
        {
          "slug": "bucketed-clip",
          "type": "clip",
          "file": {
            "sm": {
              "mp4": {"url": "https://example.com/bucket.mp4"},
              "gif": {"url": "https://example.com/bucket.gif"},
              "webp": {"url": "https://example.com/bucket.webp"}
            },
            "url": "https://example.com/clip.mp4",
            "thumbnail_url_webp": "https://example.com/clip-thumbnail.webp"
          }
        }
        """#.utf8)
        let bucketedClip = try JSONDecoder().decode(KlipyMedia.self, from: bucketData)
        XCTAssertEqual(bucketedClip.mp4URL?.absoluteString, "https://example.com/bucket.mp4")
        XCTAssertEqual(bucketedClip.gifURL?.absoluteString, "https://example.com/bucket.gif")
        XCTAssertEqual(bucketedClip.webpURL?.absoluteString, "https://example.com/bucket.webp")
        XCTAssertEqual(bucketedClip.previewURL, bucketedClip.webpURL)

        let existingInitializer = KlipyMediaFile(mp4: flatClip.mp4URL, gif: flatClip.gifURL, webp: flatClip.webpURL)
        XCTAssertNil(existingInitializer.url)
        XCTAssertNil(existingInitializer.thumbnailURL)
        XCTAssertNil(existingInitializer.thumbnailURLWebP)
    }
}
