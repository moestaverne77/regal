import Foundation

/// Eine Export-Vorlage: Text mit Platzhaltern wie {{title}}. Die Zeilen für jeden Artikel stehen zwischen
/// {{#items}} und {{/items}}.
struct ExportTemplate: Identifiable, Hashable {
    let id: String
    let name: String
    let ext: String
    let blurb: String
    let body: String
    var isHTML: Bool { ext == "html" }
    var escapes: Bool { ext == "html" }

    static let customID = "custom"

    static let builtIn: [ExportTemplate] = [grid, table, markdown, diary]

    static let grid = ExportTemplate(id: "grid", name: String(localized: "Webseite mit Covern"), ext: "html",
        blurb: String(localized: "Cover-Raster mit Suchfeld, nach Typ gruppiert. Zum Teilen oder als Webseite."), body: """
        <!doctype html><html lang="{{lang}}"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1"><title>{{name}}</title>
        <style>
        :root{color-scheme:light dark;font-family:-apple-system,system-ui,sans-serif}
        body{margin:0;padding:24px;max-width:1100px;margin-inline:auto}
        h1{margin:0 0 4px}h2{grid-column:1/-1;margin:28px 0 4px;font-size:1.2rem}
        input{width:100%;padding:10px 12px;font-size:1rem;border-radius:10px;border:1px solid #8884;margin:12px 0}
        .grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(130px,1fr));gap:18px}
        figure{margin:0}img,.ph{width:100%;aspect-ratio:2/3;object-fit:cover;border-radius:6px;background:#8883;display:block}
        figcaption{font-size:.8rem;margin-top:6px;display:flex;flex-direction:column}figcaption span{color:gray}
        </style></head><body>
        <h1>{{name}}</h1><p>{{count}} {{t_items}} · {{t_asof}} {{date}}</p>
        <input placeholder="{{t_search}}" oninput="for(const f of document.querySelectorAll('figure'))f.hidden=!f.dataset.q.includes(this.value.toLowerCase())">
        <div class="grid">
        {{#items}}{{#groupHeader}}<h2>{{groupHeader}}</h2>{{/groupHeader}}
        <figure data-q="{{search}}">{{#cover}}<img src="{{cover}}" alt="">{{/cover}}{{^cover}}<div class="ph"></div>{{/cover}}<figcaption><b>{{title}}</b><span>{{creator}}{{#year}} · {{year}}{{/year}}</span>{{#seriesLabel}}<span>{{seriesLabel}}</span>{{/seriesLabel}}</figcaption></figure>
        {{/items}}
        </div></body></html>
        """)

    static let table = ExportTemplate(id: "table", name: String(localized: "Tabelle zum Ausdrucken"), ext: "html",
        blurb: String(localized: "Schlichte Liste mit Titel, Autor, Reihe, Jahr, Bewertung und Wert. Druckt sich gut."), body: """
        <!doctype html><html lang="{{lang}}"><head><meta charset="utf-8"><title>{{name}}</title>
        <style>
        body{font:13px -apple-system,system-ui,sans-serif;margin:24px;color:#111}
        h1{margin:0}p{color:#666}h2{margin:22px 0 6px;font-size:15px}
        table{border-collapse:collapse;width:100%}th,td{text-align:left;padding:4px 8px;border-bottom:1px solid #ddd}
        th{font-size:11px;text-transform:uppercase;color:#666}td.r{text-align:right;white-space:nowrap}
        </style></head><body>
        <h1>{{name}}</h1><p>{{count}} {{t_items}} · {{t_asof}} {{date}}{{#totalValue}} · {{t_estimated}} {{totalValue}}{{/totalValue}}</p>
        <table>
        <tr><th>{{t_title}}</th><th>{{t_creator}}</th><th>{{t_series}}</th><th>{{t_year}}</th><th>{{t_rating}}</th><th class="r">{{t_value}}</th></tr>
        {{#items}}{{#groupHeader}}<tr><td colspan="6"><h2>{{groupHeader}}</h2></td></tr>{{/groupHeader}}
        <tr><td>{{title}}</td><td>{{creator}}</td><td>{{seriesLabel}}</td><td>{{year}}</td><td>{{rating}}</td><td class="r">{{value}}</td></tr>
        {{/items}}
        </table></body></html>
        """)

    static let markdown = ExportTemplate(id: "markdown", name: String(localized: "Textliste (Markdown)"), ext: "md",
        blurb: String(localized: "Einfache Liste als Text – für Notizen, Foren oder E-Mails."), body: """
        # {{name}}

        {{count}} {{t_items}} · {{t_asof}} {{date}}

        {{#items}}{{#groupHeader}}
        ## {{groupHeader}}

        {{/groupHeader}}- **{{title}}**{{#creator}} – {{creator}}{{/creator}}{{#year}} ({{year}}){{/year}}{{#seriesLabel}} · {{seriesLabel}}{{/seriesLabel}}{{#rating}} {{rating}}{{/rating}}
        {{/items}}
        """)

    static let diary = ExportTemplate(id: "diary", name: String(localized: "Lese- und Spieltagebuch (Markdown)"), ext: "md",
        blurb: String(localized: "Erledigte Artikel mit Datum, Bewertung und Kurzkritik. Am besten mit „Erledigte“ und Sortierung „Beendet am“."), body: """
        # {{name}}

        {{#items}}## {{title}}{{#creator}} – {{creator}}{{/creator}}
        {{#finished}}{{t_finished}} {{finished}}{{/finished}}{{#started}} ({{t_started}} {{started}}){{/started}} {{rating}}
        {{#review}}
        {{review}}
        {{/review}}

        {{/items}}
        """)

    static func find(_ id: String) -> ExportTemplate? { builtIn.first { $0.id == id } }

    /// Platzhalter für die Hilfe im Editor.
    static let placeholderHelp = String(localized: """
    Pro Artikel (zwischen {{#items}} und {{/items}}): {{title}}, {{creator}}, {{kind}}, {{year}}, {{genre}}, {{publisher}}, {{language}}, \
    {{barcode}}, {{condition}}, {{location}}, {{tags}}, {{series}}, {{seriesNumber}}, {{seriesLabel}}, {{rating}} (Sterne), \
    {{status}}, {{started}}, {{finished}}, {{review}}, {{notes}}, {{summary}}, {{pages}}, {{value}}, {{purchasePrice}}, \
    {{purchaseDate}}, {{loan}}, {{cover}} (Bild für <img src>), {{index}}, {{search}}, {{groupHeader}}.
    Überall: {{name}}, {{count}}, {{date}}, {{totalValue}}, {{totalPurchase}}.
    Bedingt: {{#year}}…{{/year}} erscheint nur, wenn ein Jahr da ist. {{^year}}…{{/year}} nur, wenn keins da ist.
    Mit drei Klammern {{{notes}}} bleibt HTML im Text unverändert.
    """)
}

enum TemplateRenderer {
    private static let blockRegex = try! NSRegularExpression(pattern: #"\{\{([#^])(\w+)\}\}(.*?)\{\{/\2\}\}"#, options: [.dotMatchesLineSeparators])
    private static let varRegex = try! NSRegularExpression(pattern: #"\{\{\{(\w+)\}\}\}|\{\{(\w+)\}\}"#)

    static func render(_ body: String, items: [Item], title: String, escapeHTML: Bool, groupByKind: Bool) -> String {
        let needsCover = body.contains("{{cover}}") || body.contains("{{{cover}}}")
        let money: (Double?) -> String = { $0.map { $0.formatted(.currency(code: "EUR")) } ?? "" }
        let total = items.compactMap(\.valueMedian).reduce(0, +)
        let paid = items.compactMap(\.purchasePrice).reduce(0, +)
        let globals: [String: String] = [
            "name": title, "count": String(items.count),
            "date": Date.now.formatted(date: .long, time: .omitted),
            "lang": String(localized: "tpl.lang"), "t_items": String(localized: "tpl.items"), "t_asof": String(localized: "tpl.asof"),
            "t_search": String(localized: "tpl.search"), "t_title": String(localized: "tpl.title"), "t_creator": String(localized: "tpl.creator"),
            "t_series": String(localized: "tpl.series"), "t_year": String(localized: "tpl.year"), "t_rating": String(localized: "tpl.rating"),
            "t_value": String(localized: "tpl.value"), "t_estimated": String(localized: "tpl.estimated"),
            "t_finished": String(localized: "tpl.finished"), "t_started": String(localized: "tpl.started"),
            "totalValue": total > 0 ? money(total) : "", "totalPurchase": paid > 0 ? money(paid) : "",
        ]

        guard let open = body.range(of: "{{#items}}"), let close = body.range(of: "{{/items}}", range: open.upperBound..<body.endIndex) else {
            return substitute(resolve(body, globals), globals, escapeHTML: escapeHTML)
        }
        let head = String(body[..<open.lowerBound])
        let row = String(body[open.upperBound..<close.lowerBound])
        let tail = String(body[close.upperBound...])

        var out = substitute(resolve(head, globals), globals, escapeHTML: escapeHTML)
        var lastKind: MediaKind?
        for (n, item) in items.enumerated() {
            var vars = globals
            vars.merge(itemVars(item, index: n + 1, cover: needsCover, money: money), uniquingKeysWith: { _, new in new })
            if groupByKind, item.kind != lastKind { vars["groupHeader"] = item.kind.title }
            lastKind = item.kind
            out += substitute(resolve(row, vars), vars, escapeHTML: escapeHTML)
        }
        out += substitute(resolve(tail, globals), globals, escapeHTML: escapeHTML)
        return out
    }

    private static func itemVars(_ i: Item, index: Int, cover: Bool, money: (Double?) -> String) -> [String: String] {
        let stars = i.rating > 0 ? String(repeating: "★", count: i.rating) + String(repeating: "☆", count: 5 - i.rating) : ""
        let day: (Date?) -> String = { $0?.formatted(date: .long, time: .omitted) ?? "" }
        return [
            "title": i.title, "creator": i.creator, "kind": i.kind.singular, "year": i.year.map(String.init) ?? "",
            "genre": i.genre, "publisher": i.publisher, "language": Languages.name(i.language), "barcode": i.barcode,
            "condition": i.condition == .unknown ? "" : i.condition.label, "location": i.location,
            "tags": i.tags.joined(separator: ", "), "series": i.series,
            "seriesNumber": i.seriesNumber.map(NameSort.numberText) ?? "", "seriesLabel": i.seriesLabel,
            "rating": stars, "status": i.status == .none ? "" : i.status.label(for: i.kind),
            "started": day(i.startedAt), "finished": day(i.finishedAt), "review": i.review,
            "notes": i.notes, "summary": i.summary, "pages": i.pageCount.map(String.init) ?? "",
            "value": money(i.valueMedian), "purchasePrice": money(i.purchasePrice), "purchaseDate": day(i.purchaseDate),
            "loan": i.activeLoan?.contactName ?? "", "index": String(index),
            "cover": cover ? (Publishing.thumbnail(i.coverData) ?? "") : "",
            "search": (i.title + " " + i.creator + " " + i.genre + " " + i.series).lowercased()
                .replacingOccurrences(of: "\"", with: "").replacingOccurrences(of: "<", with: ""),
            "groupHeader": "",
        ]
    }

    /// Wertet {{#name}}…{{/name}} (nur wenn gefüllt) und {{^name}}…{{/name}} (nur wenn leer) aus.
    private static func resolve(_ text: String, _ vars: [String: String]) -> String {
        var current = text
        for _ in 0..<8 {
            let ns = current as NSString
            let matches = blockRegex.matches(in: current, range: NSRange(location: 0, length: ns.length))
            if matches.isEmpty { break }
            var result = ""
            var cursor = 0
            for m in matches {
                result += ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor))
                let positive = ns.substring(with: m.range(at: 1)) == "#"
                let name = ns.substring(with: m.range(at: 2))
                let inner = ns.substring(with: m.range(at: 3))
                let filled = !(vars[name] ?? "").isEmpty
                if filled == positive { result += inner }
                cursor = m.range.location + m.range.length
            }
            result += ns.substring(from: cursor)
            current = result
        }
        return current
    }

    private static func substitute(_ text: String, _ vars: [String: String], escapeHTML: Bool) -> String {
        let ns = text as NSString
        var result = ""
        var cursor = 0
        for m in varRegex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            result += ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor))
            if m.range(at: 1).location != NSNotFound {                      // {{{raw}}}
                result += vars[ns.substring(with: m.range(at: 1))] ?? ""
            } else {
                let name = ns.substring(with: m.range(at: 2))
                let value = vars[name] ?? ""
                result += (escapeHTML && name != "cover") ? Publishing.esc(value) : value
            }
            cursor = m.range.location + m.range.length
        }
        result += ns.substring(from: cursor)
        return result
    }
}
