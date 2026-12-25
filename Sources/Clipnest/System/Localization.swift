import Foundation

/// Interface text. The Russian text is the key; translations are in Resources/<language>.lproj/Localizable.strings.
/// `%@` in the text is replaced with `args`, in order.
func L(_ key: String, _ args: String...) -> String {
    let text = Bundle.main.localizedString(forKey: key, value: key, table: nil)
    return args.isEmpty ? text : String(format: text, arguments: args)
}

/// Picks the form for a number: "файл|файла|файлов" (1, 2, 5) in Russian and Ukrainian, "file|files" in English.
func plural(_ n: Int, _ forms: String) -> String {
    pluralForm(n, of: L(forms))
}

func pluralForm(_ n: Int, of forms: String) -> String {
    let f = forms.components(separatedBy: "|")
    guard f.count == 3 else { return n == 1 ? f[0] : f[f.count - 1] }
    let n10 = n % 10, n100 = n % 100
    if n10 == 1 && n100 != 11 { return f[0] }
    if (2...4).contains(n10) && !(12...14).contains(n100) { return f[1] }
    return f[2]
}

/// Locale of the interface language, which may differ from the system region.
let appLocale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")

func number(_ n: Int) -> String { n.formatted(.number.locale(appLocale)) }
