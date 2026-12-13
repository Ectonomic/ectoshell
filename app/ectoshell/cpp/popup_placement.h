#pragma once

#include <QtCore/QObject>
#include <QtCore/QRectF>
#include <QtCore/QVariantMap>
#include <QtGui/QWindow>
#include <QtQml/qqmlregistration.h>

// Tells the desktop where a pop-up window is to stand against the window it was asked from, so that the desktop
// can turn it over where there is no room. A program on Wayland is not told where its windows are, so a pop-up is
// placed as a rectangle of its parent window (the control it opens from, or the point of the pointer) and which way
// it grows from that; the compositor then flips it over the rectangle where the screen ends (a drop-down list that
// would have run off the foot of the screen opens above its control), and slides it along an edge it still overruns.
//
// Qt's Wayland plugin reads this from dynamic properties of the pop-up's QWindow when it makes the xdg_positioner
// (qtbase, plugins/platforms/wayland/plugins/shellintegration/xdg-shell/qwaylandxdgshell.cpp, `createPositioner`):
// `_q_waylandPopupAnchorRect` (a QRect in the parent window's pixels), `_q_waylandPopupAnchor` and
// `_q_waylandPopupGravity` (Qt::Edges), `_q_waylandPopupConstraintAdjustment` (the xdg_positioner bits, a uint). They
// are set before the window is shown. On another platform they are not read, and the window's own place stands.
class PopupPlacement : public QObject
{
    Q_OBJECT
    QML_ELEMENT

public:
    explicit PopupPlacement(QObject *parent = nullptr);

    // Place `popup` against `anchor`, a rectangle in its transient parent's pixels. A control (`fromControl`): the
    // pop-up opens below the control, its left edge on the control's, and turns over to open above it. A point
    // (a pop-up opened at the pointer): the pop-up's corner is at the point, and it turns over the point.
    Q_INVOKABLE void place(QWindow *popup, const QRectF &anchor, bool fromControl);
    // What was asked of the desktop for a pop-up, for a check: {rect, anchor, gravity, adjustment}, or an empty map.
    Q_INVOKABLE QVariantMap asked(QWindow *popup) const;
};
