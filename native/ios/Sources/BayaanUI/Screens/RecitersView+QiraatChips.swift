import BayaanCoreModels
import SwiftUI

#if os(iOS)
import UIKit
#endif

extension BrowseAllRecitersView {
    // MARK: - Canonical 10-Qira'at Teacher -> Student Horizontal Chip Strip (`BrowseReciters.tsx:867-897`)

    private func teacherAccessibilitySlug(_ teacher: QiraatTeacherInfoModel) -> String {
        if !teacher.i18nPersonKey.isEmpty {
            return teacher.i18nPersonKey
        }
        return teacher.key
            .lowercased()
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: " ", with: "_")
    }

    private func studentAccessibilitySlug(_ student: String) -> String {
        student
            .lowercased()
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: " ", with: "_")
    }

    func hierarchicalQiraatChipBar(layout: BrowseRecitersLayout) -> some View {
        // Each chip has a margin of its own, so the row starts that much earlier.
        let inset = layout.isTablet
            ? layout.tabletMargin - BayaanScale.ms(2)
            : BayaanScale.ms(16)

        return Group {
            if layout.wrapsChips {
                RtlFlowLayout(horizontalSpacing: BayaanScale.ms(8), verticalSpacing: BayaanScale.ms(8)) {
                    qiraatChips
                }
                .padding(.horizontal, inset)
                .padding(.vertical, BayaanScale.ms(6))
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: BayaanScale.ms(8)) {
                        qiraatChips
                    }
                    .padding(.horizontal, inset)
                    .padding(.vertical, BayaanScale.ms(6))
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("browse_reciters_qiraat_bar")
    }

    @ViewBuilder
    private var qiraatChips: some View {
        // The filter sheet's rewayat are not part of this strip (`isAllSelected`); Clear All drops them.
        let isAllActive = selectedTeacherKey == nil
            && selectedStudentName == nil
            && activeRawRewayatName == nil
        qiraatChip(
            title: BayaanLocalizedText.t(
                engine,
                "home:browse.allChip",
                language: language,
                en: "All",
                ar: "الكل"
            ),
            active: isAllActive,
            id: "all"
        ) {
            withAnimation(.easeInOut(duration: 0.16)) {
                selectedTeacherKey = nil
                selectedStudentName = nil
                activeRawRewayatName = nil
            }
        }

        if let teacher = selectedTeacherInfo {
            // Expanded Student -> `A'n` -> Teacher mode (`BrowseReciters.tsx:225-268`)
            let displayedStudents: [String] = {
                if let activeStudent = selectedStudentName,
                   availableStudentsForSelectedTeacher.contains(activeStudent) {
                    return [activeStudent]
                }
                return availableStudentsForSelectedTeacher
            }()

            ForEach(displayedStudents, id: \.self) { student in
                let label = engine.qiraatPersonLabel(name: student, arabic: language == .ar)
                qiraatChip(
                    title: label,
                    active: selectedStudentName == student,
                    id: "student_\(studentAccessibilitySlug(student))"
                ) {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        selectedStudentName = (selectedStudentName == student) ? nil : student
                        activeRawRewayatName = nil
                    }
                }
            }

            if !displayedStudents.isEmpty {
                Text(
                    BayaanLocalizedText.t(
                        engine,
                        "home:browse.rewayahSeparator",
                        language: language,
                        en: "A'n",
                        ar: "عن"
                    )
                )
                .font(BayaanFont.ui(size: BayaanScale.ms(11.5), weight: .semibold, language: language))
                .foregroundStyle(theme.textTertiary)
                .padding(.horizontal, BayaanScale.ms(6))
                .padding(.vertical, BayaanScale.ms(6))
                .padding(.horizontal, BayaanScale.ms(2))
            }

            Button {
                isSearchFocused = false
                withAnimation(.easeInOut(duration: 0.16)) {
                    selectedTeacherKey = nil
                    selectedStudentName = nil
                    activeRawRewayatName = nil
                }
            } label: {
                HStack(spacing: BayaanScale.ms(5)) {
                    Text(language == .ar ? teacher.nameAr : teacher.nameEn)
                        .font(BayaanFont.ui(size: BayaanScale.ms(12), weight: .semibold, language: language))
                    M5FeatherIconView(.x, size: BayaanScale.ms(12), color: theme.text)
                }
                .foregroundStyle(theme.text)
                .padding(.horizontal, BayaanScale.ms(12) + 1)
                .padding(.vertical, BayaanScale.ms(6) + 1)
                .background(
                    theme.text.opacity(0.10),
                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(16), style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: BayaanScale.ms(16), style: .continuous)
                        .strokeBorder(theme.text.opacity(0.20), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .padding(.horizontal, BayaanScale.ms(2))
            .accessibilityAddTraits(.isSelected)
            .accessibilityIdentifier("browse_reciters_chip_teacher_\(teacherAccessibilitySlug(teacher))")
        } else {
            // Root Level: Canonical 10 Qira'at Teachers from Rust
            ForEach(canonicalTeachers) { teacher in
                qiraatChip(
                    title: language == .ar ? teacher.nameAr : teacher.nameEn,
                    active: false,
                    id: "teacher_\(teacherAccessibilitySlug(teacher))"
                ) {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        activeRawRewayatName = nil
                        selectedTeacherKey = teacher.key
                        selectedStudentName = nil
                    }
                }
            }
        }
    }

    private func qiraatChip(
        title: String,
        active: Bool,
        id: String,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            isSearchFocused = false
            action()
        } label: {
            Text(title)
                .font(BayaanFont.ui(
                    size: BayaanScale.ms(12),
                    weight: active ? .semibold : .medium,
                    language: language
                ))
                .foregroundStyle(active ? theme.text : theme.textTertiary)
                .padding(.horizontal, BayaanScale.ms(12) + 1)
                .padding(.vertical, BayaanScale.ms(6) + 1)
                .background(
                    active ? theme.text.opacity(0.10) : theme.text.opacity(0.04),
                    in: RoundedRectangle(cornerRadius: BayaanScale.ms(16), style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: BayaanScale.ms(16), style: .continuous)
                        .strokeBorder(
                            active ? theme.text.opacity(0.20) : theme.text.opacity(0.06),
                            lineWidth: 1
                        )
                )
        }
        .buttonStyle(.plain)
        .padding(.horizontal, BayaanScale.ms(2))
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("browse_reciters_chip_\(id)")
    }
}
