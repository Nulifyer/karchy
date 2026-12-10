#include "graph.h"

#include "sampler.h"

#include <QSGFlatColorMaterial>
#include <QQuickWindow>
#include <QSGGeometryNode>
#include <cmath>

Graph::Graph(QQuickItem *parent) : QQuickItem(parent) {
  setFlag(ItemHasContents, true);
  // The newest point enters from beyond the right edge while it slides.
  setClip(true);
  m_frame.setSingleShot(true);
  m_frame.setTimerType(Qt::PreciseTimer);
  connect(&m_frame, &QTimer::timeout, this, [this] {
    if (isVisible()) update();
  });
}

void Graph::componentComplete() {
  QQuickItem::componentComplete();
  if (!m_sampler) setSampler(Sampler::instance());
}

void Graph::setSampler(Sampler *s) {
  if (m_sampler == s) return;
  if (m_tick) disconnect(m_tick);
  m_sampler = s;
  if (s) m_tick = connect(s, &Sampler::tickChanged, this, &Graph::newReading);
  updateTop();
  update();
  Q_EMIT samplerChanged();
}

#define SETTER(name, member, signal)                                                                                   \
  if (member == v) return;                                                                                             \
  member = v;                                                                                                          \
  Q_EMIT signal();                                                                                                     \
  update();

void Graph::setSeries(const QString &v) {
  SETTER(series, m_series, seriesChanged)
  updateTop();
}
void Graph::setSeries2(const QString &v) {
  SETTER(series2, m_series2, seriesChanged)
  updateTop();
}
void Graph::setCeiling(qreal v) {
  SETTER(ceiling, m_ceiling, ceilingChanged)
  updateTop();
}
void Graph::setColor(const QColor &v) { SETTER(color, m_color, styleChanged) }
void Graph::setColor2(const QColor &v) { SETTER(color2, m_color2, styleChanged) }
void Graph::setFillOpacity(qreal v) { SETTER(fillOpacity, m_fillOpacity, styleChanged) }
void Graph::setGridColor(const QColor &v) { SETTER(gridColor, m_gridColor, styleChanged) }
void Graph::setGridLines(int v) { SETTER(gridLines, m_gridLines, styleChanged) }
void Graph::setLineWidth(qreal v) { SETTER(lineWidth, m_lineWidth, styleChanged) }
void Graph::setSlide(bool v) { SETTER(slide, m_slide, styleChanged) }
#undef SETTER

void Graph::geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry) {
  QQuickItem::geometryChange(newGeometry, oldGeometry);
  update();
}

void Graph::itemChange(ItemChange change, const ItemChangeData &value) {
  QQuickItem::itemChange(change, value);
  // Shown again: draw where the history stands now.
  if (change == ItemVisibleHasChanged && value.boolValue) update();
}

void Graph::newReading() {
  updateTop();
  if (isVisible()) update();
}

void Graph::updateTop() {
  qreal top = m_ceiling;
  if (top <= 0) {
    double most = 0;
    for (const QString &name : {m_series, m_series2}) {
      const Sampler::Series *s = m_sampler && !name.isEmpty() ? m_sampler->series(name) : nullptr;
      if (s)
        for (int i = 0; i < s->count; i++) most = std::max(most, s->at(i));
    }
    // Rounded up to 1, 2 or 5 times a power of ten.
    if (most <= 0) {
      top = 1;
    } else {
      const double e = std::pow(10.0, std::floor(std::log10(most)));
      const double m = most / e;
      top = (m <= 1 ? 1 : m <= 2 ? 2 : m <= 5 ? 5 : 10) * e;
    }
  }
  if (!qFuzzyCompare(top, m_top)) {
    m_top = top;
    Q_EMIT axisTopChanged();
  }
}

namespace {

QSGGeometryNode *child(QSGNode *root, int i) { return static_cast<QSGGeometryNode *>(root->childAtIndex(i)); }

QSGGeometryNode *makeNode(QSGGeometry::DrawingMode mode) {
  auto *node = new QSGGeometryNode;
  auto *geometry = new QSGGeometry(QSGGeometry::defaultAttributes_Point2D(), 0);
  geometry->setDrawingMode(mode);
  node->setGeometry(geometry);
  node->setFlag(QSGNode::OwnsGeometry);
  auto *material = new QSGFlatColorMaterial;
  node->setMaterial(material);
  node->setFlag(QSGNode::OwnsMaterial);
  return node;
}

void paintColor(QSGGeometryNode *node, QColor c, qreal opacity) {
  c.setAlphaF(float(c.alphaF() * opacity));
  auto *m = static_cast<QSGFlatColorMaterial *>(node->material());
  if (m->color() != c) {
    m->setColor(c);
    node->markDirty(QSGNode::DirtyMaterial);
  }
}

// The line as a strip of quads (a line wider than one pixel isn't drawn by
// every scene graph backend), and the area under it.
void fill(QSGGeometryNode *line, QSGGeometryNode *area, const QVector<QPointF> &pts, qreal width, qreal bottom, bool withArea) {
  const int n = int(pts.size());
  QSGGeometry *lg = line->geometry();
  lg->allocate(n >= 2 ? n * 2 : 0);
  QSGGeometry *ag = area->geometry();
  ag->allocate(n >= 2 && withArea ? n * 2 : 0);
  if (n < 2) {
    line->markDirty(QSGNode::DirtyGeometry);
    area->markDirty(QSGNode::DirtyGeometry);
    return;
  }
  auto *lv = lg->vertexDataAsPoint2D();
  const qreal half = width / 2;
  for (int i = 0; i < n; i++) {
    // The normal at a point: the average of its two segments', so joins
    // keep their width; capped where a spike would make the miter long.
    QPointF d1 = i > 0 ? pts[i] - pts[i - 1] : pts[1] - pts[0];
    QPointF d2 = i < n - 1 ? pts[i + 1] - pts[i] : d1;
    const auto unit = [](QPointF p) {
      const qreal l = std::hypot(p.x(), p.y());
      return l > 0 ? p / l : QPointF(1, 0);
    };
    d1 = unit(d1);
    d2 = unit(d2);
    QPointF t = unit(d1 + d2);
    QPointF normal(-t.y(), t.x());
    const qreal dot = normal.x() * -d1.y() + normal.y() * d1.x();
    const qreal miter = half / std::max(0.35, dot);
    lv[i * 2].set(float(pts[i].x() + normal.x() * miter), float(pts[i].y() + normal.y() * miter));
    lv[i * 2 + 1].set(float(pts[i].x() - normal.x() * miter), float(pts[i].y() - normal.y() * miter));
  }
  if (withArea) {
    auto *av = ag->vertexDataAsPoint2D();
    for (int i = 0; i < n; i++) {
      av[i * 2].set(float(pts[i].x()), float(pts[i].y()));
      av[i * 2 + 1].set(float(pts[i].x()), float(bottom));
    }
  }
  line->markDirty(QSGNode::DirtyGeometry);
  area->markDirty(QSGNode::DirtyGeometry);
}

} // namespace

QSGNode *Graph::updatePaintNode(QSGNode *old, UpdatePaintNodeData *) {
  QSGNode *root = old;
  if (!root) {
    root = new QSGNode;
    root->appendChildNode(makeNode(QSGGeometry::DrawLines));         // grid
    root->appendChildNode(makeNode(QSGGeometry::DrawTriangleStrip)); // area 1
    root->appendChildNode(makeNode(QSGGeometry::DrawTriangleStrip)); // line 1
    root->appendChildNode(makeNode(QSGGeometry::DrawTriangleStrip)); // area 2
    root->appendChildNode(makeNode(QSGGeometry::DrawTriangleStrip)); // line 2
  }
  const qreal w = width(), h = height();
  const Sampler *sampler = m_sampler;
  const Sampler::Series *s1 = sampler && !m_series.isEmpty() ? sampler->series(m_series) : nullptr;
  const Sampler::Series *s2 = sampler && !m_series2.isEmpty() ? sampler->series(m_series2) : nullptr;

  // How far between the last reading and the next one: the newest point
  // starts one step beyond the right edge and reaches it as the next
  // reading is due.
  qreal frac = 1;
  bool moving = false;
  if (sampler && m_slide && (s1 || s2)) {
    frac = std::clamp((sampler->now() - sampler->arrivedAt()) / sampler->interval(), 0.0, 1.0);
    moving = frac < 1 && (sampler->active() || sampler->recording());
    if (!(sampler->active() || sampler->recording())) frac = 1;
  }

  // Grid.
  QSGGeometryNode *grid = child(root, 0);
  const int lines = m_gridColor.alpha() > 0 && w > 0 ? m_gridLines : 0;
  grid->geometry()->allocate(lines * 2);
  grid->geometry()->setLineWidth(1);
  auto *gv = grid->geometry()->vertexDataAsPoint2D();
  for (int i = 0; i < lines; i++) {
    const float y = float(std::round(h * (i + 1) / (lines + 1)) + 0.5);
    gv[i * 2].set(0, y);
    gv[i * 2 + 1].set(float(w), y);
  }
  grid->markDirty(QSGNode::DirtyGeometry);
  paintColor(grid, m_gridColor, 1);

  const qreal step = w / (Sampler::kHistory - 1);
  // How far the newest point still is beyond the edge, in whole device
  // pixels: a move smaller than a pixel shows nothing, so the next frame
  // is asked for when the next pixel is due.
  qreal ahead = (1 - frac) * step;
  if (moving) {
    const qreal dpr = window() ? window()->effectiveDevicePixelRatio() : 1;
    const qreal stepPx = step * dpr;
    const qreal leftPx = (1 - frac) * stepPx;
    const qreal shownPx = std::ceil(leftPx);
    ahead = shownPx / dpr;
    if (stepPx > 0 && shownPx > 0) {
      const int ms = std::max(33, int(std::ceil((leftPx - (shownPx - 1)) / stepPx * sampler->interval())));
      QMetaObject::invokeMethod(this, [this, ms] { m_frame.start(ms); }, Qt::QueuedConnection);
    }
  }
  const qreal top = m_top > 0 ? m_top : 1;
  const auto points = [&](const Sampler::Series *s) {
    QVector<QPointF> pts;
    if (!s || w <= 0 || h <= 0) return pts;
    pts.reserve(s->count);
    for (int i = 0; i < s->count; i++) {
      const int fromNewest = s->count - 1 - i;
      const qreal x = w + ahead - fromNewest * step;
      const qreal v = std::clamp(s->at(i) / top, 0.0, 1.0);
      pts << QPointF(x, h - v * (h - m_lineWidth / 2) - m_lineWidth / 4);
    }
    return pts;
  };
  const bool area = m_fillOpacity > 0;
  fill(child(root, 2), child(root, 1), points(s1), m_lineWidth, h, area);
  fill(child(root, 4), child(root, 3), points(s2), m_lineWidth, h, area);
  paintColor(child(root, 1), m_color, m_fillOpacity);
  paintColor(child(root, 2), m_color, 1);
  paintColor(child(root, 3), m_color2, m_fillOpacity);
  paintColor(child(root, 4), m_color2, 1);

  return root;
}
