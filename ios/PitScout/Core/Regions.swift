import Foundation

enum Regions {
    static let usStates: [String: String] = ["AL": "Alabama", "AK": "Alaska", "AZ": "Arizona", "AR": "Arkansas", "CA": "California", "CO": "Colorado", "CT": "Connecticut", "DE": "Delaware", "DC": "District of Columbia", "FL": "Florida", "GA": "Georgia", "HI": "Hawaii", "ID": "Idaho", "IL": "Illinois", "IN": "Indiana", "IA": "Iowa", "KS": "Kansas", "KY": "Kentucky", "LA": "Louisiana", "ME": "Maine", "MD": "Maryland", "MA": "Massachusetts", "MI": "Michigan", "MN": "Minnesota", "MS": "Mississippi", "MO": "Missouri", "MT": "Montana", "NE": "Nebraska", "NV": "Nevada", "NH": "New Hampshire", "NJ": "New Jersey", "NM": "New Mexico", "NY": "New York", "NC": "North Carolina", "ND": "North Dakota", "OH": "Ohio", "OK": "Oklahoma", "OR": "Oregon", "PA": "Pennsylvania", "RI": "Rhode Island", "SC": "South Carolina", "SD": "South Dakota", "TN": "Tennessee", "TX": "Texas", "UT": "Utah", "VT": "Vermont", "VA": "Virginia", "WA": "Washington", "WV": "West Virginia", "WI": "Wisconsin", "WY": "Wyoming", "PR": "Puerto Rico"]
    static let caProvinces: [String: String] = ["AB": "Alberta", "BC": "British Columbia", "MB": "Manitoba", "NB": "New Brunswick", "NL": "Newfoundland and Labrador", "NS": "Nova Scotia", "ON": "Ontario", "PE": "Prince Edward Island", "QC": "Quebec", "SK": "Saskatchewan", "NT": "Northwest Territories", "NU": "Nunavut", "YT": "Yukon"]

    static let labels: [String: String] = [
        "All": "All regions", "UnitedStates": "United States (all)", "International": "International (all)",
        "USCA": "California (all)", "USCALA": "California – Los Angeles", "USCALS": "California – LA South", "USCANO": "California – NorCal", "USCASD": "California – San Diego",
        "USNY": "New York (all)", "USNYEX": "New York – Excelsior", "USNYLI": "New York – Long Island", "USNYNY": "New York – NYC",
        "USTX": "Texas (all)", "USTXCE": "Texas – Central", "USTXHO": "Texas – Houston", "USTXNO": "Texas – North", "USTXSO": "Texas – South", "USTXWP": "Texas – West & Panhandle",
        "USCHS": "Chesapeake (MD/VA/DC)", "USMOKS": "Missouri & Kansas", "USARL": "Arkansas – LR", "USFCT": "Florida – FCT",
        "CAAB": "Canada – Alberta", "CABC": "Canada – British Columbia", "CANL": "Canada – Newfoundland", "CAON": "Canada – Ontario", "CAQC": "Canada – Québec",
        "FPE": "FIRST Premier Events", "CMPIC": "Championship", "CMPZ2": "Championship (2)", "ONADOD": "DoDEA Overseas", "ECB": "Ecuador (B)", "IND": "India (IND)", "HKG": "Hong Kong",
    ]

    static let all: [String] = ["All", "UnitedStates", "International", "USAK", "USAL", "USAR", "USARL", "USAZ", "USCA", "USCALA", "USCALS", "USCANO", "USCASD", "USCHS", "USCO", "USCT", "USDE", "USFCT", "USFL", "USGA", "USHI", "USIA", "USID", "USIL", "USIN", "USKY", "USLA", "USMA", "USMD", "USMI", "USMN", "USMOKS", "USMS", "USMT", "USNC", "USND", "USNE", "USNH", "USNJ", "USNM", "USNV", "USNY", "USNYEX", "USNYLI", "USNYNY", "USOH", "USOK", "USOR", "USPA", "USPR", "USRI", "USSC", "USTN", "USTX", "USTXCE", "USTXHO", "USTXNO", "USTXSO", "USTXWP", "USUT", "USVA", "USVT", "USWA", "USWI", "USWV", "USWY", "CAAB", "CABC", "CANL", "CAON", "CAQC", "AE", "AR", "AU", "BR", "CN", "CO", "CY", "DE", "EC", "ECB", "EG", "ES", "FR", "GB", "GR", "HKG", "HT", "HU", "ID", "IL", "IN", "IND", "IT", "JM", "JP", "KR", "KW", "KZ", "LT", "LY", "MA", "MD", "MX", "MY", "NG", "NL", "NZ", "PA", "PL", "PT", "PY", "QA", "RO", "RU", "SA", "SV", "TH", "TR", "TT", "TW", "UA", "VE", "VN", "ZA", "FPE", "CMPIC", "CMPZ2", "ONADOD"]

    static func label(_ r: String) -> String {
        if let l = labels[r] { return l }
        if r.count == 4, r.hasPrefix("US"), let s = usStates[String(r.suffix(2))] { return s }
        if r.count == 2, let n = Locale(identifier: "en_US").localizedString(forRegionCode: r) { return n }
        return r
    }

    static let broad: Set<String> = ["All", "UnitedStates", "International"]

    struct Group: Identifiable { let name: String; let codes: [String]; var id: String { name } }
    static let groups: [Group] = {
        var g: [String: [String]] = [:]
        for r in all {
            let k: String
            if broad.contains(r) { k = "Everywhere" }
            else if r.hasPrefix("US") { k = "United States" }
            else if r.hasPrefix("CA") && r.count == 4 { k = "Canada" }
            else if ["FPE", "CMPIC", "CMPZ2", "ONADOD"].contains(r) { k = "Special" }
            else { k = "International" }
            g[k, default: []].append(r)
        }
        return ["Everywhere", "United States", "Canada", "International", "Special"].map { name in
            let codes = g[name] ?? []
            return Group(name: name, codes: name == "Everywhere" ? codes : codes.sorted { label($0) < label($1) })
        }
    }()
}
