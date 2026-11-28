import Foundation
import Testing
@testable import CreativeVaultCore

@Suite("Which file a drag hands over")
struct DragFileChoiceTests {
    private let folder = URL(fileURLWithPath: "/Library/spaces/inspiration/2026-11-13-hero", isDirectory: true)
    private let readyFile = URL(fileURLWithPath: "/Support/DesignExport/01M7A4/Hero.svg")

    @Test("the layers or the original once made, for every kind that offers a drag file")
    func ready() {
        for kind in [SaveKind.section, .page, .motion, .icon, .image, .colours] {
            #expect(DragFileChoice.choose(kind: kind, optionHeld: false, readyFile: readyFile, folderURL: folder) == readyFile, "\(kind)")
        }
    }

    @Test("Option held as the drag starts always gives the folder")
    func option() {
        for kind in SaveKind.allCases {
            #expect(DragFileChoice.choose(kind: kind, optionHeld: true, readyFile: readyFile, folderURL: folder) == folder, "\(kind)")
        }
    }

    @Test("nothing ready gives the folder, as before")
    func notReady() {
        for kind in SaveKind.allCases {
            #expect(DragFileChoice.choose(kind: kind, optionHeld: false, readyFile: nil, folderURL: folder) == folder, "\(kind)")
        }
        #expect(DragFileChoice.choose(kind: nil, optionHeld: false, readyFile: readyFile, folderURL: folder) == folder)
    }

    @Test("kinds without a drag file keep the folder even when a file is there")
    func otherKinds() {
        for kind in [SaveKind.font, .link, .post, .video, .prompt, .code, .board, .note, .book, .unknown("later")] {
            #expect(DragFileChoice.choose(kind: kind, optionHeld: false, readyFile: readyFile, folderURL: folder) == folder, "\(kind)")
        }
    }
}
