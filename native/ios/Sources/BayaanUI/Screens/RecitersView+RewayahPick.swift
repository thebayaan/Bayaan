import BayaanCoreModels

// MARK: - Rewayah of a Picked Reciter (`BrowseReciters.tsx`, `utils/rewayatPreference.ts`)

/// Which of a reciter's rewayat the browse screen opens or plays.
enum ReciterRewayahPick {
    static let preferenceKeyPrefix = "reciterPreferences:"

    /// First stream of the filtered teacher and student, else of the teacher alone.
    /// `nil` without a teacher filter, or when the reciter has no stream of that teacher.
    static func matchingRewayatId(
        in streams: [CatalogRewayatStream],
        teacher: String?,
        student: String?,
        engine: any BayaanEngineProtocol
    ) -> String? {
        guard let teacher else { return nil }
        let ofTeacher = streams.compactMap { stream -> (id: String, student: String)? in
            guard let resolved = engine.resolveRewayatTeacherStudent(rawName: stream.rawName),
                  resolved.teacher == teacher
            else { return nil }
            return (stream.id, resolved.student)
        }
        if let student, let exact = ofTeacher.first(where: { $0.student == student }) {
            return exact.id
        }
        return ofTeacher.first?.id
    }

    static func streams(
        _ streams: [CatalogRewayatStream],
        withSurah surahId: UInt16
    ) -> [CatalogRewayatStream] {
        streams.filter { $0.surahList.isEmpty || $0.surahList.contains(surahId) }
    }

    /// The stream that plays one surah: the filtered rewayah, then the one last chosen for this
    /// reciter, then the first. Only streams that have the surah count.
    static func stream(
        forSurah surahId: UInt16,
        in all: [CatalogRewayatStream],
        filteredId: String?,
        preferredId: String?
    ) -> CatalogRewayatStream? {
        let available = streams(all, withSurah: surahId)
        for id in [filteredId, preferredId].compactMap({ $0 }) {
            if let match = available.first(where: { $0.id == id }) {
                return match
            }
        }
        return available.first
    }
}
