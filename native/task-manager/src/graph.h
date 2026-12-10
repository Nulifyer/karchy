#pragma once

#include <QColor>
#include <QPointer>
#include <QQuickItem>
#include <QTimer>
#include <QtQml/qqmlregistration.h>

#include "sampler.h"

// A history graph drawn on the scene graph: a line and the area under it,
// for one series of the sampler (two for read and write, down and up).
// Between readings it slides left a whole device pixel at a time, asking
// for a frame only when the next pixel is due (a wide graph about a dozen
// a second, a small one a few); with slide false it steps once a reading.
// It asks for frames only while it is visible and a reading has come since
// it last stood still.
class Graph : public QQuickItem {
  Q_OBJECT
  QML_ELEMENT

  Q_PROPERTY(Sampler *sampler READ sampler WRITE setSampler NOTIFY samplerChanged)
  Q_PROPERTY(QString series READ series WRITE setSeries NOTIFY seriesChanged)
  Q_PROPERTY(QString series2 READ series2 WRITE setSeries2 NOTIFY seriesChanged)
  // 0: the largest value in view, rounded up to a 1, 2 or 5 step.
  Q_PROPERTY(qreal ceiling READ ceiling WRITE setCeiling NOTIFY ceilingChanged)
  Q_PROPERTY(QColor color READ color WRITE setColor NOTIFY styleChanged)
  Q_PROPERTY(QColor color2 READ color2 WRITE setColor2 NOTIFY styleChanged)
  Q_PROPERTY(qreal fillOpacity READ fillOpacity WRITE setFillOpacity NOTIFY styleChanged)
  Q_PROPERTY(QColor gridColor READ gridColor WRITE setGridColor NOTIFY styleChanged)
  Q_PROPERTY(int gridLines READ gridLines WRITE setGridLines NOTIFY styleChanged)
  Q_PROPERTY(qreal lineWidth READ lineWidth WRITE setLineWidth NOTIFY styleChanged)
  Q_PROPERTY(bool slide READ slide WRITE setSlide NOTIFY styleChanged)
  // The ceiling in use, for the axis label. Not "top": every Item has a
  // final property of that name (its anchor line).
  Q_PROPERTY(qreal axisTop READ axisTop NOTIFY axisTopChanged)

public:
  explicit Graph(QQuickItem *parent = nullptr);

  Sampler *sampler() const { return m_sampler; }
  void setSampler(Sampler *s);
  QString series() const { return m_series; }
  void setSeries(const QString &v);
  QString series2() const { return m_series2; }
  void setSeries2(const QString &v);
  qreal ceiling() const { return m_ceiling; }
  void setCeiling(qreal v);
  QColor color() const { return m_color; }
  void setColor(const QColor &v);
  QColor color2() const { return m_color2; }
  void setColor2(const QColor &v);
  qreal fillOpacity() const { return m_fillOpacity; }
  void setFillOpacity(qreal v);
  QColor gridColor() const { return m_gridColor; }
  void setGridColor(const QColor &v);
  int gridLines() const { return m_gridLines; }
  void setGridLines(int v);
  qreal lineWidth() const { return m_lineWidth; }
  void setLineWidth(qreal v);
  bool slide() const { return m_slide; }
  void setSlide(bool v);
  qreal axisTop() const { return m_top; }

Q_SIGNALS:
  void samplerChanged();
  void seriesChanged();
  void ceilingChanged();
  void styleChanged();
  void axisTopChanged();

protected:
  void componentComplete() override;
  QSGNode *updatePaintNode(QSGNode *old, UpdatePaintNodeData *) override;
  void geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry) override;
  void itemChange(ItemChange change, const ItemChangeData &value) override;

private:
  void newReading();
  void updateTop();

  QPointer<Sampler> m_sampler;
  QString m_series, m_series2;
  qreal m_ceiling = 0, m_top = 1, m_fillOpacity = 0.18, m_lineWidth = 1.5;
  QColor m_color = QColor(0x3b, 0x82, 0xf6), m_color2 = QColor(0xf5, 0x9e, 0x0b), m_gridColor = Qt::transparent;
  int m_gridLines = 0;
  bool m_slide = true;
  QMetaObject::Connection m_tick;
  QTimer m_frame;
};
