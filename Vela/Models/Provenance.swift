import Foundation

/// Proof that an assistant-built playlist was recorded in the Mindcorpus vault.
///
/// It holds only what is needed to look the entry up and check its hash chain. It never holds
/// the note's text, and there is deliberately no field for a token, URL or credential.
struct ProvenanceReceipt: Codable, Hashable, Sendable {
    /// The only vault space Vela accepts. Receipts from any other space, `personal` included,
    /// are rejected so the two can't be mixed.
    static let requiredSpace = "vela"

    let entryID: String
    let space: String
    let entryHash: String
    let previousHash: String?
    let recordedAt: Date
    /// The model that built the playlist, as recorded in the vault.
    let author: String

    init(
        entryID: String,
        space: String,
        entryHash: String,
        previousHash: String?,
        recordedAt: Date,
        author: String
    ) throws {
        self.entryID = entryID
        self.space = space
        self.entryHash = entryHash
        self.previousHash = previousHash
        self.recordedAt = recordedAt
        self.author = author
        try validate()
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        entryID = try container.decode(String.self, forKey: .entryID)
        space = try container.decode(String.self, forKey: .space)
        entryHash = try container.decode(String.self, forKey: .entryHash)
        previousHash = try container.decodeIfPresent(String.self, forKey: .previousHash)
        recordedAt = try container.decode(Date.self, forKey: .recordedAt)
        author = try container.decode(String.self, forKey: .author)
        try validate()
    }

    private func validate() throws {
        guard space == Self.requiredSpace else {
            throw ProvenanceError.wrongSpace(space)
        }
        guard !entryID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ProvenanceError.missingField("entry ID")
        }
        guard !entryHash.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ProvenanceError.missingField("entry hash")
        }
        guard !author.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ProvenanceError.missingField("author")
        }
    }
}

enum ProvenanceError: LocalizedError, Equatable {
    case wrongSpace(String)
    case missingField(String)

    var errorDescription: String? {
        switch self {
        case .wrongSpace(let space):
            "This receipt is from the “\(space)” space. Vela only accepts receipts from “\(ProvenanceReceipt.requiredSpace)”."
        case .missingField(let field):
            "This receipt has no \(field)."
        }
    }
}
