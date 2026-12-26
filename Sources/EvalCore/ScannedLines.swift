import Foundation

/// The lines read in a photo beside those of the sheet they go to, and what they give together.
struct ScannedLines {
    /// The lines with the signs that handwriting leaves out: `0,5 m v²` is a product where m is
    /// a mass, but `5 m/s` stays a speed.
    let written: [String]
    private let lines: [String]
    private let sheet: [String]
    /// The sheet with the lines as they were read, then as they are written.
    private let (read, evaluated): (NotebookEngine.EvaluatedSheet, NotebookEngine.EvaluatedSheet)

    /// The lines as the sheet makes the most of them, each name in one case: `V = 5 m/s` above
    /// `E = 0,5 * m * v²` declares v. A name changes only if fewer lines are left without a value,
    /// or with a value that is no usual quantity.
    static func fitting(_ lines: [String], in sheet: [String]) -> [String] {
        guard NotebookEngine.accepts(sheet + lines) else { return lines }
        let read = ScannedLines(separatingNames(in: lines, sheet), in: sheet), names = read.ambiguousNames
        guard read.doubts > 0, !names.isEmpty else { return read.written }
        // All of them at once, since `F = k * x` may need two, then each as it was read or otherwise.
        var spellings = names.compactMapValues(\.first)
        var best = ScannedLines(read.writing(spellings), in: sheet)
        if best.doubts >= read.doubts { (best, spellings) = (read, [:]) }
        for (name, choices) in names.sorted(by: { $0.key < $1.key }) {
            for choice in [nil] + choices where choice != spellings[name] {
                var others = spellings
                others[name] = choice
                let other = ScannedLines(read.writing(others), in: sheet)
                if other.doubts < best.doubts || (choice == nil && other.doubts == best.doubts) { (best, spellings) = (other, others) }
            }
        }
        return best.written
    }

    /// The lines with the signs that handwriting leaves out between letters: `m * g * h` for `mgh`.
    private static func separatingNames(in lines: [String], _ sheet: [String]) -> [String] {
        let advisor = NotebookEngine().evaluatedSheet(sheet + lines).advisor
        return lines.indices.map { advisor.separatedNames(at: sheet.count + $0) ?? lines[$0] }
    }

    private init(_ lines: [String], in sheet: [String]) {
        self.lines = lines
        self.sheet = sheet
        read = NotebookEngine().evaluatedSheet(sheet + lines)
        let advisor = read.advisor
        written = lines.indices.map { advisor.writtenProduct(at: sheet.count + $0) ?? lines[$0] }
        evaluated = written == lines ? read : NotebookEngine().evaluatedSheet(sheet + written)
    }

    /// How many lines have no value, or one that is no usual quantity.
    private var doubts: Int {
        evaluated.outcomes.count { $0.isFailure || $0.quantity?.dimension.isUsual == false }
    }

    // MARK: Case

    /// A name in a line of the photo.
    private struct Name {
        let text: String
        /// Its characters in the line.
        let range: Range<Int>
        /// How much to trust its case.
        let weight: Int
    }

    /// The letters that look the same in both cases, once written by hand.
    private static let lookAlikes = Set("CKOPSUVWXYZ")

    /// What two names have in common when only the case of such letters tells them apart.
    private static func folded(_ name: String) -> String {
        String(name.map { lookAlikes.contains($0) ? Character($0.lowercased()) : $0 })
    }

    /// The names of the photo that may have been read in the wrong case, by what their spellings
    /// have in common, with these spellings, the likeliest first.
    private var ambiguousNames: [String: [String]] {
        var weights: [String: [String: Int]] = [:]
        for name in lines.indices.flatMap(names) { weights[Self.folded(name.text), default: [:]][name.text, default: 0] += name.weight }
        for line in read.lines.prefix(sheet.count) {
            for name in Set([line.name].compactMap { $0 } + line.members.flatMap(\.names)) {
                weights[Self.folded(name)]?[name, default: 0] += 4
            }
        }
        // E = m * C², where only the catalogue knows c.
        for name in weights.keys where ConstantCatalog.lookup(name) != nil { weights[name]?[name, default: 0] += 0 }
        // A small 2 is easily read as v' or v2.
        for (folded, spellings) in weights {
            for name in spellings.keys {
                guard let last = name.last, last == "2" || last == "3" || ExpressionParser.isPrime(last), let first = name.dropLast().last,
                      first.isLetter || first == ")" else { continue }
                weights[folded]?[name.dropLast() + (last == "3" ? "³" : "²"), default: 0] += 0
            }
        }
        return weights.filter { _, spellings in
            // Names that are both declared are two names: P is a power and p a pressure.
            spellings.count > 1 && spellings.keys.count(where: isDeclared) < 2
        }.mapValues { spellings in
            spellings.sorted { ($0.value, $0.key) > ($1.value, $1.key) }.map(\.key)
        }
    }

    private func isDeclared(_ name: String) -> Bool { !read.resolver.declarations(of: name).isEmpty }

    /// The lines with these names written this way wherever they only differ by their case.
    private func writing(_ spellings: [String: String]) -> [String] {
        lines.indices.map { index in
            var characters = Array(lines[index])
            for name in names(ofLine: index) {
                // All the spellings of a name have the same length.
                if let spelling = spellings[Self.folded(name.text)] { characters.replaceSubrange(name.range, with: spelling) }
            }
            return String(characters)
        }
    }

    /// The names that a line declares and uses. The units after a number are none, but V may be a
    /// variable in `0,5 m V²`, where m is one.
    private func names(ofLine index: Int) -> [Name] {
        let line = read.lines[sheet.count + index]
        var members = line.members
        // v = …, or f(x) = …
        if line.kind == .definition, let separator = line.syntax.separatorRange {
            let left = String(line.source[..<separator.lowerBound])
            if let parser = try? ExpressionParser(left) {
                members.append(ParsedMember(text: left, offset: 0, sheetNames: read.names, parser: parser))
            }
        }
        let start = line.source.prefix(while: \.isWhitespace).count
        return members.flatMap { member in
            func name(at index: Int, isUnit: Bool) -> Name? {
                guard let text = member.name(at: index) else { return nil }
                let range = member.characters(index..<index + 1)
                // Recognizers like a line to start with a capital.
                let isFirst = range.lowerBound == start
                let weight = isUnit || (isFirst && text.first?.isUppercase == true) ? 1 : isFirst ? 3 : 2
                return Name(text: text, range: range, weight: weight)
            }
            let products = member.parser.suffixes.filter { member.name(at: $0.units.lowerBound).map(isDeclared) == true }
            let factors = products.flatMap { $0.units.dropFirst() }.filter { ![.multiply, .divide].contains(member.tokens[$0 - 1].kind) }
            return member.nameIndices.compactMap { name(at: $0, isUnit: false) } + factors.compactMap { name(at: $0, isUnit: true) }
        }
    }
}
