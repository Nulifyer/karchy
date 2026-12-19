#pragma once

#include <QRegularExpression>
#include <QString>
#include <QVector>

// What the search box asks for, as Files reads it: words separated by
// spaces, every one of which a name must match, in any order. A word in
// double quotes keeps its spaces. A word matches where it appears anywhere
// in the name, case ignored, and a word without accents also finds names
// with them ("resume" finds "Résumé"; "Résumé" doesn't find "Resume"), as
// GLib's g_str_match_string does.
//
// A word with a `*` or `?` in it is a shell pattern (fnmatch's `*`, `?`,
// `[abc]`, `[!abc]`, `[a-z]`), matched against the whole name: `*.pdf`
// finds report.pdf, not report.pdf.bak. A word with a `/` in it is matched
// against the path under the folder searched ("photos/2024" finds
// Photos/2024/a.jpg), a pattern with `**` crossing folders
// (`src/**/*.cpp`); such a word matches from any folder of that path, or,
// starting with `/`, only from the folder searched. A backslash makes the
// next character an ordinary one (`\*` finds a real `*`). A pattern the
// shell's rules can't read (`[z-a]`) is plain text.
namespace SearchQuery {

// What a result found in a folder looked in last (a cache) loses from its
// score, so it ranks after everything else.
constexpr int Late = 400;

struct Word {
  // Case folded, in composed form.
  QString text;
  bool glob = false;
  // Matched against the path under the folder searched, not the name.
  bool path = false;
  // A pattern: what it matches, over the folded name or path.
  QRegularExpression pattern;
  // The same word: a pattern's escapes count (`\*x*` isn't `*x*`).
  bool operator==(const Word &o) const {
    return text == o.text && glob == o.glob && path == o.path && pattern.pattern() == o.pattern.pattern();
  }
};

struct Query {
  QVector<Word> words;
  bool isEmpty() const { return words.isEmpty(); }
};

Query parse(const QString &text);

// A name or path as the words are compared with it: case folded, composed;
// and without its accents.
QString fold(const QString &s);
QString bare(const QString &folded);

// One name to test against a query, folded once.
struct Subject {
  explicit Subject(const QString &name, const QString &rel = {});
  QString name;  // as it is
  QString rel;   // the folder it is in, under the folder searched
  QString folded;
  QString bareName;  // folded without accents; empty when it has none
  QString path() const { return rel.isEmpty() ? name : rel + '/' + name; }
};

bool matches(const Query &q, const Subject &s);
// How well a name that matches fits, for the order of search results:
// higher first. How well its words fit (the whole name, its start, a
// word's start, anywhere), how near the folder searched it is (as Nautilus
// ranks: 100, less 10 a folder down), and how lately it changed.
int score(const Query &q, const Subject &s, qint64 modifiedMs, qint64 nowMs);

// Whether everything `after` finds is among what `before` found: words
// kept as they were, the last one only made longer, and words added.
bool refines(const QString &before, const QString &after);

}
