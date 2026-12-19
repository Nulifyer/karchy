// What Files' search box matches and how it ranks (native/files/src/
// searchquery.*), on names alone: words, accents, shell patterns, paths,
// the order of results, and which changes only narrow a search. Built and
// run by tests/files-native.sh. Prints a PASS or FAIL line for each check,
// and ALL PASS at the end.
#include "searchquery.h"

#include <cstdio>

namespace {

int fails = 0;

void check(const char *what, bool ok) {
  std::printf("%s %s\n", ok ? "PASS" : "FAIL", what);
  if (!ok) ++fails;
}

bool finds(const QString &query, const QString &name, const QString &rel = {}) {
  return SearchQuery::matches(SearchQuery::parse(query), SearchQuery::Subject(name, rel));
}

int scoreOf(const QString &query, const QString &name, const QString &rel = {}) {
  return SearchQuery::score(SearchQuery::parse(query), SearchQuery::Subject(name, rel), 0, 0);
}

}

int main() {
  // Words: each one, in any order, anywhere in the name.
  check("every word must match, in any order", finds("tax 2024", "2024 Tax Return.pdf"));
  check("a word that isn't there finds nothing", !finds("tax 2025", "2024 Tax Return.pdf"));
  check("a word matches inside another", finds("port", "report.txt"));
  check("case doesn't matter", finds("REPORT", "Report.txt"));
  check("quotes keep a phrase's spaces", finds("\"my file\"", "my file.txt") && !finds("\"my file\"", "file my.txt"));
  check("extra spaces around words are ignored", finds("  tax   2024 ", "2024 Tax.pdf"));

  // Accents: without them a word finds names with them, not the other way.
  check("resume finds Résumé", finds("resume", QString::fromUtf8("Résumé.pdf")));
  check("résumé finds Résumé", finds(QString::fromUtf8("résumé"), QString::fromUtf8("Résumé.pdf")));
  check("résumé doesn't find Resume", !finds(QString::fromUtf8("résumé"), "Resume.pdf"));
  check("a decomposed name (from a Mac) is found both ways",
    finds("resume", QString::fromUtf8("Re\u0301sume\u0301.txt")) && finds(QString::fromUtf8("résumé"), QString::fromUtf8("Re\u0301sume\u0301.txt")));
  check("ø reads as o, ß as ss", finds("smorrebrod", QString::fromUtf8("Smørrebrød.txt")) && finds("strasse", QString::fromUtf8("Straße.txt")));

  // Shell patterns: the whole name.
  check("*.pdf finds report.pdf", finds("*.pdf", "report.pdf"));
  check("*.pdf doesn't find report.pdf.bak", !finds("*.pdf", "report.pdf.bak"));
  check("a pattern ignores case", finds("*.PDF", "scan.pdf"));
  check("? is one character", finds("rep?rt*", "report.txt") && !finds("rep?rt", "repoort"));
  check("[ab] is one of them, either case", finds("[ab]*.txt", "a1.txt") && finds("[ab]*.txt", "B.txt") && !finds("[ab]*.txt", "c.txt"));
  check("[!ab] is any other", finds("[!ab]*", "c.txt") && !finds("[!ab]*", "a.txt"));
  check("[a-c] is a range", finds("[a-c]x*", "bx.txt") && !finds("[a-c]x*", "dx.txt"));
  check("an unclosed [ is a [", finds("[abc*", "[abc1") && !finds("[abc*", "abc1"));
  check("a pattern finds accented names too", finds("*resume*", QString::fromUtf8("Mon Résumé.odt")));
  check("a pattern and a word together", finds("*.pdf tax", "tax 2024.pdf") && !finds("*.pdf tax", "rent.pdf"));

  // Characters that aren't wildcards.
  check("[2024] without * or ? is plain text", finds("[2024]", "Photos [2024]") && !finds("[2024]", "Photos 2"));
  check("\\* is a real *", finds("\\*", "a*b.txt") && !finds("\\*", "ab.txt"));
  check("\\*.txt is plain text", finds("\\*.txt", "x*.txt") && !finds("\\*.txt", "x.txt"));
  check("a * in quotes is a *", finds("\"*\"", "a*b") && !finds("\"*\"", "ab"));

  // Paths under the folder searched.
  check("photos/2024 finds what is in Photos/2024", finds("photos/2024", "a.jpg", "Pictures/Photos/2024"));
  check("photos/2024 finds the folder itself", finds("photos/2024", "2024", "Pictures/Photos"));
  check("a path word doesn't find what is elsewhere", !finds("photos/2024", "a.jpg", "Pictures/2024"));
  check("src/**/*.cpp: under src, any folders down", finds("src/**/*.cpp", "b.cpp", "proj/src/a/deep"));
  check("src/**/*.cpp: right in src too", finds("src/**/*.cpp", "b.cpp", "proj/src"));
  check("src/**/*.cpp: not under lib", !finds("src/**/*.cpp", "b.cpp", "proj/lib"));
  check("src/**/*.cpp: not report.cpp.bak", !finds("src/**/*.cpp", "b.cpp.bak", "src"));
  check("src/*.cpp: a single * stays in one folder", finds("src/*.cpp", "a.cpp", "src") && !finds("src/*.cpp", "a.cpp", "src/x"));
  check("a pattern path matches at a folder's start", !finds("rc/*.cpp", "a.cpp", "src"));
  check("/src/*.cpp: from the folder searched only", finds("/src/*.cpp", "a.cpp", "src") && !finds("/src/*.cpp", "a.cpp", "x/src"));
  check("/src/a: a plain path from the folder searched only", finds("/src/a", "a.txt", "src") && !finds("/src/a", "a.txt", "x/src"));
  check("a pattern the shell's rules can't read is plain text", finds("[z-a]*", "[z-a]*.txt") && !finds("[z-a]*", "b.txt"));

  // The order of results.
  check("the whole name before its start", scoreOf("report", "report.pdf") > scoreOf("report", "reports.pdf"));
  check("its start before a word's start", scoreOf("rep", "report.pdf") > scoreOf("rep", "my rep.pdf"));
  check("a word's start before the middle of one", scoreOf("port", "my-port.txt") > scoreOf("port", "report.txt"));
  check("a capital in camelCase starts a word", scoreOf("port", "myPort.txt") > scoreOf("port", "export.txt"));
  check("near the folder before deep in it", scoreOf("notes", "notes.txt") > scoreOf("notes", "notes.txt", "a/b/c"));
  check("the whole name deep down before a middle match up top",
    scoreOf("notes", "notes.txt", "a/b/c/d/e/f/g/h") > scoreOf("notes", "footnotes.txt"));
  const qint64 now = 1'800'000'000'000;
  const auto q = SearchQuery::parse("notes");
  const SearchQuery::Subject s("notes.txt");
  check("changed lately before long ago", SearchQuery::score(q, s, now - 3600'000, now) > SearchQuery::score(q, s, now - 400LL * 86400'000, now));

  // A change that only narrows needs no new search.
  check("a word made longer narrows", SearchQuery::refines("tax", "taxes"));
  check("a word added narrows", SearchQuery::refines("tax", "tax 2024"));
  check("the same words narrow", SearchQuery::refines("tax", "tax"));
  check("a word made shorter doesn't", !SearchQuery::refines("tax 2024", "tax 202"));
  check("a shorter last word doesn't", !SearchQuery::refines("tax", "ta"));
  check("an earlier word changed doesn't", !SearchQuery::refines("a b", "ax b"));
  check("a later word longer does", SearchQuery::refines("a b", "a bc"));
  check("a pattern made longer doesn't", !SearchQuery::refines("*.pdf", "*.pdfx"));
  check("a word that becomes a pattern doesn't", !SearchQuery::refines("tax", "tax*"));
  check("a word that becomes a path doesn't", !SearchQuery::refines("photos", "photos/2024"));
  check("an escape taken out of a pattern doesn't", !SearchQuery::refines("\\*x*", "*x*") && !SearchQuery::refines("\\[ab]*", "[ab]*"));
  check("a path from / made longer at its end does", SearchQuery::refines("/src", "/src/a"));
  check("a path from / that no longer starts there doesn't", !SearchQuery::refines("/src", "a/src"));
  check("only quotes is no word", SearchQuery::parse("\"\"").isEmpty());

  std::printf(fails == 0 ? "ALL PASS\n" : "%d FAILED\n", fails);
  return fails == 0 ? 0 : 1;
}
