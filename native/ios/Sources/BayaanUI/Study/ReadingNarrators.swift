import BayaanCoreModels

/// The names in the Readings section: narrators under their readers (`wordReadingsLabels.ts`).
enum ReadingNarrators {
    private typealias Person = (key: String, en: String, ar: String)

    private static func narrator(_ rewayah: RewayahId) -> Person {
        switch rewayah {
        case .hafs: ("hafs", "Hafs", "حفص")
        case .shubah: ("shubah", "Shu'bah", "شعبة")
        case .bazzi: ("bazzi", "Al-Bazzi", "البزي")
        case .qunbul: ("qunbul", "Qunbul", "قنبل")
        case .warsh: ("warsh", "Warsh", "ورش")
        case .qalun: ("qalun", "Qalun", "قالون")
        case .duri: ("duri", "Al-Duri", "الدوري")
        case .susi: ("susi", "Al-Susi", "السوسي")
        }
    }

    private static func reader(_ rewayah: RewayahId) -> Person {
        switch rewayah {
        case .hafs, .shubah: ("asim", "Asim", "عاصم")
        case .bazzi, .qunbul: ("ibnKathir", "Ibn Kathir", "ابن كثير")
        case .warsh, .qalun: ("nafi", "Nafi'", "نافع")
        case .duri, .susi: ("abuAmr", "Abu Amr", "أبو عمرو")
        }
    }

    private static func person(_ person: Person, engine: (any BayaanEngineProtocol)?, language: LanguageCode) -> String {
        BayaanPlayerStudyL10n.t(
            "content:rewayat.people.\(person.key)", engine: engine, language: language, en: person.en, ar: person.ar
        )
    }

    static func name(_ rewayah: RewayahId, engine: (any BayaanEngineProtocol)?, language: LanguageCode) -> String {
        person(narrator(rewayah), engine: engine, language: language)
    }

    /// "Hafs, Shu'bah (Asim) · Warsh (Nafi')", readers in member order.
    static func line(_ rewayat: [RewayahId], engine: (any BayaanEngineProtocol)?, language: LanguageCode) -> String {
        var clusters: [(reader: Person, members: [RewayahId])] = []
        for rewayah in rewayat {
            let own = reader(rewayah)
            if let index = clusters.firstIndex(where: { $0.reader.key == own.key }) {
                clusters[index].members.append(rewayah)
            } else {
                clusters.append((own, [rewayah]))
            }
        }
        let listSeparator = BayaanPlayerStudyL10n.t(
            "sheets:wordReadings.listSeparator", engine: engine, language: language, en: ", ", ar: "، "
        )
        let clusterSeparator = BayaanPlayerStudyL10n.t(
            "sheets:wordReadings.clusterSeparator", engine: engine, language: language, en: " · ", ar: " · "
        )
        return clusters.map { cluster in
            let names = cluster.members
                .map { name($0, engine: engine, language: language) }
                .joined(separator: listSeparator)
            return BayaanPlayerStudyL10n.tWith(
                "sheets:wordReadings.narrators",
                params: [
                    TranslationParam(key: "narrators", value: names),
                    TranslationParam(key: "reader", value: person(cluster.reader, engine: engine, language: language)),
                ],
                engine: engine,
                language: language,
                en: "{{narrators}} ({{reader}})",
                ar: "{{narrators}} ({{reader}})"
            )
        }
        .joined(separator: clusterSeparator)
    }

    /// The one sentence a screen reader says for a group's text and readers.
    static func groupLabel(
        _ group: WordReadingGroupModel,
        current: RewayahId,
        engine: (any BayaanEngineProtocol)?,
        language: LanguageCode
    ) -> String {
        let includesCurrent = group.members.contains(current)
        let (key, en, ar): (String, String, String) = switch (group.kind == .omitted, includesCurrent) {
        case (true, true):
            (
                "sheets:wordReadings.notReadA11yCurrent",
                "Not read by {{narrators}}, including the current rewayah",
                "لا يقرؤها {{narrators}}، ومنها الرواية الحالية"
            )
        case (true, false):
            ("sheets:wordReadings.notReadA11y", "Not read by {{narrators}}", "لا يقرؤها {{narrators}}")
        case (false, true):
            (
                "sheets:wordReadings.groupA11yCurrent",
                "{{text}}, read by {{narrators}}, including the current rewayah",
                "{{text}}، بقراءة {{narrators}}، ومنها الرواية الحالية"
            )
        case (false, false):
            ("sheets:wordReadings.groupA11y", "{{text}}, read by {{narrators}}", "{{text}}، بقراءة {{narrators}}")
        }
        return BayaanPlayerStudyL10n.tWith(
            key,
            params: [
                TranslationParam(key: "text", value: group.text),
                TranslationParam(key: "narrators", value: line(group.members, engine: engine, language: language)),
            ],
            engine: engine,
            language: language,
            en: en,
            ar: ar
        )
    }
}
