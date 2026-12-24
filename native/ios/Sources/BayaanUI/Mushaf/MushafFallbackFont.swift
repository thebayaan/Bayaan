/// The bundled file of the font that owns a line's fallback glyphs, looked up by the family name
/// Rust reports (`FfiShapedLine.fallback_font_family`). Glyph ids only fit the font they come from,
/// so an unknown family has no file.
enum MushafFallbackFont {
    static func filename(family: String?) -> String? {
        switch family {
        case "DigitalKhatt New Madina": "DigitalKhattFont.otf"
        default: nil
        }
    }
}
