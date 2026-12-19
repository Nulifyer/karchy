#include "searchquery.h"

#include <QHash>

#include <algorithm>

namespace SearchQuery {

namespace {

struct Char {
  QChar c;
  bool literal;  // escaped, or in quotes: never a wildcard
};

bool ascii(const QString &s) {
  for (const QChar c : s)
    if (c.unicode() >= 0x80) return false;
  return true;
}

// Letters that are no letter plus an accent, and so keep what they are
// when the accents go: ø is o and ß is ss, as g_str_to_ascii has them.
const QHash<QChar, QString> &plainLetters() {
  static const QHash<QChar, QString> map = {
    {QChar(0x00F8), "o"}, {QChar(0x0142), "l"}, {QChar(0x0111), "d"}, {QChar(0x00DF), "ss"},
    {QChar(0x00E6), "ae"}, {QChar(0x0153), "oe"}, {QChar(0x0131), "i"}, {QChar(0x00FE), "th"},
    {QChar(0x00F0), "d"}, {QChar(0x0127), "h"},
  };
  return map;
}

// The words of the box, each character marked when it can't be a wildcard.
QVector<QVector<Char>> tokens(const QString &text) {
  QVector<QVector<Char>> out;
  QVector<Char> cur;
  bool quoted = false;
  const int n = text.size();
  for (int i = 0; i < n; ++i) {
    const QChar c = text[i];
    if (c == '\\' && i + 1 < n) { cur.push_back({text[++i], true}); continue; }
    if (c == '"') { quoted = !quoted; continue; }
    if (!quoted && c.isSpace()) {
      if (!cur.isEmpty()) out.push_back(cur);
      cur.clear();
      continue;
    }
    cur.push_back({c, quoted});
  }
  if (!cur.isEmpty()) out.push_back(cur);
  return out;
}

QString classChar(const QString &folded) {
  QString out;
  for (const QChar c : folded) {
    if (c == '\\' || c == ']' || c == '[' || c == '^' || c == '-') out += '\\';
    out += c;
  }
  return out;
}

// A word's pattern as a regular expression over the folded name or path.
QString patternOf(const QVector<Char> &w, bool path) {
  QString re;
  int i = 0;
  const int n = w.size();
  bool anchored = false;
  if (path && n > 0 && w[0].c == '/') { anchored = true; i = 1; }
  while (i < n) {
    const Char ch = w[i];
    if (!ch.literal && ch.c == '*') {
      if (i + 1 < n && !w[i + 1].literal && w[i + 1].c == '*') {
        i += 2;
        // `**/` is any number of folders, none too; `**` alone anything.
        if (i < n && w[i].c == '/') { re += "(?:.*/)?"; ++i; }
        else re += ".*";
        continue;
      }
      re += "[^/]*";
      ++i;
      continue;
    }
    if (!ch.literal && ch.c == '?') { re += "[^/]"; ++i; continue; }
    if (!ch.literal && ch.c == '[') {
      int j = i + 1;
      bool negated = false;
      if (j < n && !w[j].literal && (w[j].c == '!' || w[j].c == '^')) { negated = true; ++j; }
      QString body;
      bool first = true, closed = false;
      for (; j < n; ++j) {
        const Char k = w[j];
        if (!k.literal && k.c == ']' && !first) { closed = true; break; }
        // A range: `-` between two characters.
        if (!k.literal && k.c == '-' && !first && j + 1 < n && !(w[j + 1].c == ']' && !w[j + 1].literal)) body += '-';
        else body += classChar(fold(QString(k.c)));
        first = false;
      }
      if (closed) {
        re += negated ? "[^/" + body + "]" : "[" + body + "]";
        i = j + 1;
        continue;
      }
      // No closing `]`: an ordinary `[`.
    }
    re += QRegularExpression::escape(fold(QString(ch.c)));
    ++i;
  }
  const QString start = !path ? "^" : anchored ? "^" : "(?:^|/)";
  return start + re + "$";
}

bool wordStart(const QString &subject, const QString &name, int at) {
  if (at == 0) return true;
  const QChar before = subject[at - 1], here = subject[at];
  if (!before.isLetterOrNumber()) return true;
  if (before.isDigit() != here.isDigit()) return true;
  // camelCase: where the name as written turns to a capital.
  return name.size() == subject.size() && name[at - 1].isLower() && name[at].isUpper();
}

int fit(const Word &w, const Subject &s) {
  if (w.glob) return 150;
  if (w.path) return 100;
  const QString &subject = s.folded.contains(w.text) || s.bareName.isEmpty() ? s.folded : s.bareName;
  const int dot = subject.lastIndexOf('.');
  if (subject == w.text || (dot > 0 && QStringView(subject).left(dot) == w.text)) return 300;
  int at = subject.indexOf(w.text);
  if (at == 0) return 200;
  for (; at >= 0; at = subject.indexOf(w.text, at + 1))
    if (wordStart(subject, s.name, at)) return 100;
  return 0;
}

}

QString fold(const QString &s) {
  if (ascii(s)) return s.toLower();
  return s.toCaseFolded().normalized(QString::NormalizationForm_C);
}

QString bare(const QString &folded) {
  if (ascii(folded)) return {};
  QString out;
  const QString split = folded.normalized(QString::NormalizationForm_D);
  out.reserve(split.size());
  const auto &plain = plainLetters();
  for (const QChar c : split) {
    const auto cat = c.category();
    if (cat == QChar::Mark_NonSpacing || cat == QChar::Mark_SpacingCombining || cat == QChar::Mark_Enclosing) continue;
    auto it = plain.constFind(c);
    if (it != plain.constEnd()) out += *it;
    else out += c;
  }
  out = out.normalized(QString::NormalizationForm_C);
  return out == folded ? QString() : out;
}

Query parse(const QString &text) {
  Query q;
  for (const auto &t : tokens(text)) {
    Word w;
    QString raw;
    for (const auto &c : t) {
      raw += c.c;
      if (!c.literal && (c.c == '*' || c.c == '?')) w.glob = true;
      if (c.c == '/') w.path = true;
    }
    w.text = fold(raw);
    if (w.glob) {
      w.pattern = QRegularExpression(patternOf(t, w.path),
        QRegularExpression::DotMatchesEverythingOption | QRegularExpression::UseUnicodePropertiesOption);
      if (!w.pattern.isValid()) { w.glob = false; w.pattern = {}; }
    }
    q.words.push_back(std::move(w));
  }
  return q;
}

Subject::Subject(const QString &n, const QString &r) : name(n), rel(r), folded(fold(n)), bareName(bare(folded)) {}

bool matches(const Query &q, const Subject &s) {
  QString path, barePath;
  bool pathDone = false;
  for (const auto &w : q.words) {
    if (w.path && !pathDone) {
      path = fold(s.path());
      barePath = bare(path);
      pathDone = true;
    }
    const QString &one = w.path ? path : s.folded;
    const QString &two = w.path ? barePath : s.bareName;
    bool ok;
    if (w.glob) ok = w.pattern.match(one).hasMatch() || (!two.isEmpty() && w.pattern.match(two).hasMatch());
    // A path word from `/` starts at the folder searched.
    else if (w.path && w.text.startsWith('/')) ok = ('/' + one).startsWith(w.text) || (!two.isEmpty() && ('/' + two).startsWith(w.text));
    else if (w.path) ok = ('/' + one).contains(w.text) || (!two.isEmpty() && ('/' + two).contains(w.text));
    else ok = one.contains(w.text) || (!two.isEmpty() && two.contains(w.text));
    if (!ok) return false;
  }
  return true;
}

int score(const Query &q, const Subject &s, qint64 modifiedMs, qint64 nowMs) {
  int text = 0;
  for (const auto &w : q.words) text += fit(w, s);
  if (!q.words.isEmpty()) text /= q.words.size();
  const int depth = s.rel.isEmpty() ? 0 : int(s.rel.count('/')) + 1;
  const int near = std::max(0, 100 - 10 * depth);
  constexpr qint64 Month = 30LL * 24 * 3600 * 1000;
  const qint64 age = nowMs - modifiedMs;
  const int recent = modifiedMs <= 0 ? 0 : age <= 0 ? 50 : age >= Month ? 0 : int(50 * (Month - age) / Month);
  return text + near + recent;
}

bool refines(const QString &before, const QString &after) {
  if (before == after) return true;
  const Query a = parse(before), b = parse(after);
  if (a.isEmpty() || b.words.size() < a.words.size()) return false;
  const int last = int(a.words.size()) - 1;
  for (int i = 0; i < last; ++i)
    if (!(a.words[i] == b.words[i])) return false;
  const Word &was = a.words[last], &now = b.words[last];
  if (was == now) return true;
  // A plain word made longer finds less: a name with the longer one in it
  // has the shorter one too. One from `/` only by adding at its end.
  if (was.glob || now.glob || was.path != now.path) return false;
  return was.path && was.text.startsWith('/') ? now.text.startsWith(was.text) : now.text.contains(was.text);
}

}
