import Foundation
import Testing
@testable import Vela

struct ProvenanceTests {
    private func receipt(space: String = "vela", hash: String = "abc123") throws -> ProvenanceReceipt {
        try ProvenanceReceipt(
            entryID: "entry-1", space: space, entryHash: hash, previousHash: nil,
            recordedAt: Date(timeIntervalSince1970: 1_790_000_000), author: "claude"
        )
    }

    @Test(arguments: ["personal", "Vela", ""])
    func receiptsFromOtherSpacesAreRejected(space: String) {
        #expect(throws: ProvenanceError.wrongSpace(space)) { try receipt(space: space) }
    }

    @Test func receiptsNeedAHash() {
        #expect(throws: ProvenanceError.missingField("entry hash")) { try receipt(hash: " ") }
    }

    @Test func editingTheSavedFileCannotSwapTheSpace() throws {
        let playlist = Playlist(name: "Mix", origin: .aiCurated(try receipt()))
        let data = try LibraryDocument(playlists: [playlist]).encoded()
        #expect(try LibraryDocument.decoded(from: data).playlists.first?.origin == playlist.origin)

        let text = String(decoding: data, as: UTF8.self)
        let edited = text.replacing(#""space" : "vela""#, with: #""space" : "personal""#)
        #expect(edited != text)
        #expect(throws: ProvenanceError.wrongSpace("personal")) {
            try LibraryDocument.decoded(from: Data(edited.utf8))
        }
    }

    /// Fails if someone adds a field to a receipt, so a credential can't slip in unnoticed.
    @Test func aReceiptHoldsOnlyTheExpectedFields() throws {
        let full = try ProvenanceReceipt(
            entryID: "1", space: "vela", entryHash: "a", previousHash: "b", recordedAt: Date(), author: "claude"
        )
        let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(full))
        let keys = try #require(object as? [String: Any]).keys
        #expect(Set(keys) == ["entryID", "space", "entryHash", "previousHash", "recordedAt", "author"])
    }
}
