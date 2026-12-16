import QtQuick
import qs.Commons

// Two windows that overlap, each with its title bar.
Desk {
  id: d
  MiniWindow {
    k: d.k
    bar: true
    x: parent.width * 0.05
    y: parent.height * 0.04
    width: parent.width * 0.56
    height: parent.height * 0.68
    Strokes { x: d.u(8); y: parent.contentTop + d.u(7); k: d.k; span: parent.width * 0.5; lines: [0.8, 0.55] }
  }
  MiniWindow {
    k: d.k
    bar: true
    current: true
    x: parent.width * 0.36
    y: parent.height * 0.28
    width: parent.width * 0.59
    height: parent.height * 0.68
    Strokes { x: d.u(8); y: parent.contentTop + d.u(7); k: d.k; span: parent.width - d.u(16); lines: [0.7, 0.5, 0.6] }
  }
}
