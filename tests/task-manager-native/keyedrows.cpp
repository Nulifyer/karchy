// KeyedRows (native/task-manager/src/keyedrows.h), the list model under
// Processes, Performance and Services, handed lists that repeat a key: the
// first row of a key is kept, the rest dropped, and every change is told to
// a view in order (QAbstractItemModelTester, which fails on a change the
// model doesn't announce). Built and run by tests/task-manager-native.sh,
// with AddressSanitizer and UndefinedBehaviorSanitizer where the compiler
// has them. Prints a PASS or FAIL line for each check, and ALL PASS.
#include "keyedrows.h"

#include <QAbstractItemModelTester>
#include <QCoreApplication>
#include <cstdio>

namespace {

struct Row {
  QString key;
  int value = 0;
  bool operator==(const Row &) const = default;
};

class Model : public KeyedRows<Row> {
public:
  QVariant data(const QModelIndex &index, int role) const override {
    if (!index.isValid() || index.row() >= m_rows.size()) return {};
    if (role == Qt::DisplayRole) return m_rows[index.row()].key;
    return role == Qt::UserRole ? QVariant(m_rows[index.row()].value) : QVariant();
  }
  void set(const QVector<Row> &rows) { apply(rows); }
  QString text() const {
    QStringList out;
    for (const Row &r : m_rows) out << QStringLiteral("%1=%2").arg(r.key).arg(r.value);
    return out.join(' ');
  }
};

int fails = 0;
void check(const char *name, const QString &got, const QString &want) {
  const bool ok = got == want;
  std::printf("%s %s%s\n", ok ? "PASS" : "FAIL", name, ok ? "" : qPrintable(" (got " + got + ", want " + want + ")"));
  if (!ok) fails++;
}

}

int main(int argc, char **argv) {
  QCoreApplication app(argc, argv);
  Model m;
  QAbstractItemModelTester tester(&m, QAbstractItemModelTester::FailureReportingMode::Fatal);

  m.set({{"a", 1}, {"b", 2}, {"a", 3}, {"c", 4}, {"b", 5}});
  check("first fill: a repeated key is one row, the first", m.text(), "a=1 b=2 c=4");

  m.set({{"c", 6}, {"a", 7}, {"c", 8}, {"b", 9}, {"a", 10}});
  check("rows already there, repeated and moved", m.text(), "c=6 a=7 b=9");

  m.set({{"d", 1}, {"d", 2}, {"b", 3}, {"e", 4}, {"b", 5}, {"e", 6}, {"d", 7}});
  check("new rows repeated among rows that left", m.text(), "d=1 b=3 e=4");

  m.set({{"x", 1}, {"x", 1}, {"x", 2}});
  check("one key only, three times", m.text(), "x=1");

  m.set({});
  check("and empty again", m.text(), "");

  m.set({{"a", 1}, {"b", 2}, {"c", 3}});
  m.set({{"c", 3}, {"b", 2}, {"a", 1}});
  check("well-formed lists as before: a new order", m.text(), "c=3 b=2 a=1");

  if (fails == 0) std::printf("ALL PASS\n");
  else std::printf("%d FAILED\n", fails);
  return fails == 0 ? 0 : 1;
}
