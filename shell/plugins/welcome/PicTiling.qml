import QtQuick
import qs.Commons

// Three windows that share the screen.
Desk {
  id: d
  MiniWindow {
    k: d.k
    current: true
    width: (parent.width - d.gap) / 2
    height: parent.height
    Strokes { x: d.u(8); y: d.u(8); k: d.k; span: parent.width - d.u(16); lines: [0.7, 0.5, 0.6] }
  }
  MiniWindow {
    k: d.k
    x: (parent.width + d.gap) / 2
    width: (parent.width - d.gap) / 2
    height: (parent.height - d.gap) / 2
    Strokes { x: d.u(8); y: d.u(8); k: d.k; span: parent.width - d.u(16); lines: [0.5, 0.75] }
  }
  MiniWindow {
    k: d.k
    x: (parent.width + d.gap) / 2
    y: (parent.height + d.gap) / 2
    width: (parent.width - d.gap) / 2
    height: (parent.height - d.gap) / 2
    Strokes { x: d.u(8); y: d.u(8); k: d.k; span: parent.width - d.u(16); lines: [0.65, 0.4] }
  }
}
