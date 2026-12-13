#include "popup_placement.h"

#include <QtCore/Qt>

namespace {
// xdg_positioner's constraint_adjustment bits (xdg-shell protocol): what the compositor may do to keep the pop-up on
// the screen. Flipping is tried before sliding.
constexpr uint kSlideX = 1;
constexpr uint kSlideY = 2;
constexpr uint kFlipY = 8;
}

PopupPlacement::PopupPlacement(QObject *parent) : QObject(parent) {}

void PopupPlacement::place(QWindow *popup, const QRectF &anchor, bool fromControl)
{
    if (!popup)
        return;
    // The rectangle stays inside the parent window, as the protocol asks, and is at least a pixel across.
    QRect rect(qRound(anchor.x()), qRound(anchor.y()), qRound(anchor.width()), qRound(anchor.height()));
    if (const QWindow *owner = popup->transientParent()) {
        const QRect room(0, 0, owner->width(), owner->height());
        rect.setWidth(qMax(1, rect.width()));
        rect.setHeight(qMax(1, rect.height()));
        rect.moveLeft(qBound(0, rect.left(), qMax(0, room.width() - rect.width())));
        rect.moveTop(qBound(0, rect.top(), qMax(0, room.height() - rect.height())));
    }
    // Below and to the right: the pop-up's left edge on the rectangle's (the control's, or the point), growing down and
    // to the right. A control's pop-up hangs from its foot; a point's from the point itself.
    const Qt::Edges anchorEdges = fromControl ? (Qt::BottomEdge | Qt::LeftEdge) : (Qt::TopEdge | Qt::LeftEdge);
    const Qt::Edges gravity = Qt::BottomEdge | Qt::RightEdge;
    // Turned over (above) where there is no room below, slid along the screen's edge to the right or left, and, where it
    // fits neither above nor below, slid up or down.
    const uint adjustment = kFlipY | kSlideX | kSlideY;
    popup->setProperty("_q_waylandPopupAnchorRect", QVariant::fromValue(rect));
    popup->setProperty("_q_waylandPopupAnchor", QVariant::fromValue(anchorEdges));
    popup->setProperty("_q_waylandPopupGravity", QVariant::fromValue(gravity));
    popup->setProperty("_q_waylandPopupConstraintAdjustment", QVariant::fromValue(adjustment));
}

QVariantMap PopupPlacement::asked(QWindow *popup) const
{
    if (!popup || !popup->property("_q_waylandPopupAnchorRect").isValid())
        return {};
    const QRect rect = popup->property("_q_waylandPopupAnchorRect").toRect();
    return {
        { "rect", QVariantList { rect.x(), rect.y(), rect.width(), rect.height() } },
        { "anchor", int(popup->property("_q_waylandPopupAnchor").value<Qt::Edges>()) },
        { "gravity", int(popup->property("_q_waylandPopupGravity").value<Qt::Edges>()) },
        { "adjustment", popup->property("_q_waylandPopupConstraintAdjustment").toUInt() },
    };
}
