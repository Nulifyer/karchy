// The line of Task manager's graphs (native/task-manager/src/stroke.h): every
// stretch is the line's width measured at a right angle to it, however steep,
// a spike's peak is rounded and not thinned, and the edges fade over one
// device pixel. Built and run by tests/task-manager-native.sh. Prints a PASS
// or FAIL line for each check; exits 1 when one fails.
#include "stroke.h"

#include <cstdio>

namespace {

int fails = 0;

void check(const char *name, bool ok) {
  std::printf("%s stroke: %s\n", ok ? "PASS" : "FAIL", name);
  if (!ok) fails++;
}

bool near(qreal a, qreal b) { return std::abs(a - b) < 1e-9; }
qreal dot(const QPointF &a, const QPointF &b) { return a.x() * b.x() + a.y() * b.y(); }

// Every cut is one long, and where it starts or ends a stretch it is at a
// right angle to it.
bool evenWidth(const QVector<QPointF> &pts) {
  const QVector<Stroke::Cut> cuts = Stroke::cuts(pts);
  for (const Stroke::Cut &c : cuts)
    if (!near(std::hypot(c.across.x(), c.across.y()), 1)) return false;
  int stretches = 0;
  for (int i = 1; i < cuts.size(); i++) {
    const QPointF along = cuts[i].at - cuts[i - 1].at;
    if (along.isNull()) continue;
    stretches++;
    if (std::abs(dot(along, cuts[i].across)) > 1e-6 || std::abs(dot(along, cuts[i - 1].across)) > 1e-6) return false;
  }
  return stretches == pts.size() - 1;
}

} // namespace

int main() {
  check("a level line keeps its width", evenWidth({{0, 10}, {9, 10}, {18, 10}}));
  check("a spike one reading wide keeps its width up to its peak", evenWidth({{0, 400}, {9, 400}, {18, 4}, {27, 400}, {36, 400}}));
  check("a spike down keeps it too", evenWidth({{0, 4}, {9, 400}, {18, 4}}));
  check("a small graph's steep steps keep it", evenWidth({{0, 59}, {2, 1}, {4, 59}, {6, 30}, {8, 31}}));

  // No two cuts next to each other turn further than a rounded corner's step.
  const QVector<Stroke::Cut> spike = Stroke::cuts({{0, 400}, {9, 4}, {18, 400}});
  bool round = spike.size() > 4;
  for (int i = 1; i < spike.size(); i++)
    round = round && dot(spike[i].across, spike[i - 1].across) >= std::cos(Stroke::kTurn) - 1e-9;
  check("a spike's peak is rounded", round);

  check("two readings at one place are no stretch", Stroke::cuts({{5, 5}, {5, 5}}).isEmpty());
  check("one reading is no line", Stroke::cuts({{5, 5}}).isEmpty() && Stroke::cuts({}).isEmpty());

  const Stroke::Edge one = Stroke::edge(1, 1), wide = Stroke::edge(1.5, 0.5);
  check("a line one device pixel wide fades from its middle", near(one.full, 0) && near(one.gone, 1));
  check("on a scaled screen the edges fade over one of its pixels", near(wide.full, 0.5) && near(wide.gone, 1));
  check("a line thinner than a pixel still has a middle", Stroke::edge(0.5, 1).full == 0);
  return fails ? 1 : 0;
}
