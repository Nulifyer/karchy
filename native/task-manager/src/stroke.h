#pragma once

#include <QPointF>
#include <QVector>
#include <algorithm>
#include <cmath>

// A line through points as a row of cuts across it, each the line's full
// width, for a graph to fill in between (graph.cpp). Every stretch between
// two points keeps its own width however steep it is, and a corner is
// rounded, so a spike one reading wide is as thick at its peak as anywhere.
namespace Stroke {

struct Cut {
  QPointF at;     // on the line
  QPointF across; // one long, at a right angle to it
};

// A corner is rounded in turns no larger than this.
constexpr qreal kTurn = M_PI / 6;

// Two cuts a stretch, and up to five more at a corner.
inline QVector<Cut> cuts(const QVector<QPointF> &pts) {
  QVector<Cut> out;
  qreal last = 0;
  for (int i = 1; i < pts.size(); i++) {
    const QPointF d = pts[i] - pts[i - 1];
    if (std::hypot(d.x(), d.y()) <= 0) continue;
    const qreal angle = std::atan2(d.y(), d.x());
    const auto cut = [&](const QPointF &p, qreal a) { out << Cut{p, QPointF(-std::sin(a), std::cos(a))}; };
    if (!out.isEmpty()) {
      const qreal turn = std::remainder(angle - last, 2 * M_PI);
      const int steps = int(std::ceil(std::abs(turn) / kTurn));
      for (int s = 1; s < steps; s++) cut(pts[i - 1], last + turn * s / steps);
    }
    cut(pts[i - 1], angle);
    cut(pts[i], angle);
    last = angle;
  }
  return out;
}

// How far from the middle of the line it is still drawn in full, and where
// it has faded out: its edges fade over one device pixel, half of it inside
// the line's width and half outside.
struct Edge {
  qreal full, gone;
};
inline Edge edge(qreal width, qreal pixel) { return {std::max(0.0, (width - pixel) / 2), (width + pixel) / 2}; }

} // namespace Stroke
