#include "terminal_view.h"
#include "app_init.h"

#include "ectoshell/src/term_bridge.cxxqt.h"

#include <QLoggingCategory>
#include <QtCore/QCoreApplication>
#include <QtCore/QDateTime>
#include <QtCore/QDir>
#include <QtCore/QDirIterator>
#include <QtCore/QFileInfo>
#include <QtCore/QLibraryInfo>
#include <QtCore/QVersionNumber>
#include <QtCore/QMimeData>
#include <QtCore/QStandardPaths>
#include <QtCore/QUrl>
#include <QtCore/QElapsedTimer>
#include <QtCore/QHash>
#include <QtCore/QSocketNotifier>
#include <QtCore/QTimer>
#include <QtGui/QClipboard>
#include <QtGui/QIcon>
#include <QtGui/QFontDatabase>
#include <QtGui/QFontInfo>
#include <QtGui/QFontMetricsF>
#include <QtGui/QGuiApplication>
#include <QtGui/QImage>
#include <QtGui/QImageReader>
#include <QtGui/QPainter>
#include <QtGui/QPainterPath>
#include <QtQuick/QSGImageNode>
#include <cmath>
#include <QtGui/QMatrix4x4>
#include <QtGui/QStyleHints>
#include <QtGui/QTextLayout>
#include <QtQuick/QQuickWindow>
#include <QtQuick/QSGClipNode>
#include <QtQuick/QSGNode>
#include <QtQuick/QSGRectangleNode>
#include <QtQuick/QSGTextNode>

#include <algorithm>
#include <optional>
#include <array>
#include <unordered_map>
#include <vector>
#include <unistd.h>

namespace {
// Bits of ecto::Run::flags; they mirror the RUN_ constants in the ecto-term crate.
constexpr quint16 RunHasBg = 1;
constexpr quint16 RunBold = 2;
constexpr quint16 RunItalic = 4;
constexpr quint16 RunUnderline = 8;
constexpr quint16 RunStrike = 16;
constexpr quint16 RunGrid = 32;

QColor color(quint32 rgb, int alpha = 255)
{
    return QColor((rgb >> 16) & 0xff, (rgb >> 8) & 0xff, rgb & 0xff, alpha);
}

// A gap that is in view: room of `lines` whole terminal lines under viewport row `row`, whose top is at `top`.
struct Placed
{
    int mark;
    int row;
    int lines;
    qreal top;
};

// Where each viewport row sits in the view's pixels once the gaps are made. The view is anchored at the bottom: a
// row has moved up by the lines of every gap that is under it or under itself (a gap goes under its mark's row), so
// the rows below a gap have not moved. Rows moved above `padY` are pushed out of the view.
struct Layout
{
    std::vector<qreal> rowTop;
    std::vector<Placed> placed;
    // The first row that is fully in view.
    int first = 0;
};

Layout makeLayout(int rows, qreal lineHeight, qreal padY, const QMap<int, int> &wanted, const rust::Vec<ecto::MarkAt> &marks)
{
    struct Want { int row; int mark; int lines; };
    std::vector<Want> wants;
    for (const ecto::MarkAt &mark : marks) {
        if (mark.state == 0 && int(mark.row) < rows && wanted.contains(int(mark.id)))
            wants.push_back({int(mark.row), int(mark.id), wanted.value(int(mark.id))});
    }
    std::sort(wants.begin(), wants.end(), [](const Want &a, const Want &b) { return a.row != b.row ? a.row < b.row : a.mark < b.mark; });

    Layout layout;
    layout.rowTop.resize(size_t(qMax(0, rows)));
    int lines = 0;
    size_t next = wants.size();
    for (int k = rows - 1; k >= 0; --k) {
        while (next > 0 && wants[next - 1].row >= k)
            lines += wants[--next].lines;
        layout.rowTop[size_t(k)] = padY + k * lineHeight - lines * lineHeight;
    }
    for (size_t i = 0; i < wants.size(); ++i) {
        qreal top = layout.rowTop[size_t(wants[i].row)] + lineHeight;
        for (size_t j = 0; j < i; ++j) {
            if (wants[j].row == wants[i].row)
                top += wants[j].lines * lineHeight;
        }
        layout.placed.push_back({wants[i].mark, wants[i].row, wants[i].lines, top});
    }
    while (layout.first < rows && layout.rowTop[size_t(layout.first)] < padY - 0.01)
        ++layout.first;
    return layout;
}

// The scene graph under the item: the ground, one node per row, the cursor and the scrollbar's thumb. The rows and
// the cursor sit under a clip that cuts at the top padding, so a row a gap pushed up and out of the view is not seen.
struct RootNode : QSGNode
{
    QSGRectangleNode *ground = nullptr;
    QSGClipNode *clip = nullptr;
    QSGNode *rows = nullptr;
    QSGRectangleNode *cursor = nullptr;
    QSGRectangleNode *thumb = nullptr;
    // The line under a link, one stretch for each row it is on.
    QSGNode *links = nullptr;
    // Under the rows: the ground of each command that failed, and the line over each command.
    QSGNode *blocks = nullptr;
};
}

// Characters that draw lines and blocks (Unicode's Box Drawing and Block Elements) are drawn here, not taken from a
// font: a font's glyph is as tall as the font, and the terminal's rows are taller, so a font's lines and blocks
// stop short of the row above and below and a drawing made of them comes apart. Drawn to the cell's own edges,
// a line meets the next cell's line and a block meets the next row's block. Ghostty and Kitty do the same.
// Returns false for a character it does not draw.
static bool boxGlyph(QQuickWindow *window, QSGNode *node, char32_t cp, const QRectF &cell, const QColor &ink)
{
    if (cp < 0x2500 || cp > 0x259F)
        return false;
    const qreal dpr = window->effectiveDevicePixelRatio();
    // Strokes are whole device pixels thick and sit on device pixels, so they are sharp at any scale.
    const qreal light = qMax<qreal>(1, std::round(1.25 * dpr)) / dpr;
    const qreal heavy = 2 * light;
    const qreal cx = std::round((cell.center().x() - light / 2) * dpr) / dpr + light / 2;
    const qreal cy = std::round((cell.center().y() - light / 2) * dpr) / dpr + light / 2;
    auto rect = [&](qreal x0, qreal y0, qreal x1, qreal y1, int alpha = 255) {
        if (x1 <= x0 || y1 <= y0)
            return;
        QSGRectangleNode *part = window->createRectangleNode();
        part->setRect(QRectF(QPointF(x0, y0), QPointF(x1, y1)));
        QColor color = ink;
        color.setAlpha(ink.alpha() * alpha / 255);
        part->setColor(color);
        node->appendChildNode(part);
    };
    const qreal l = cell.left(), r = cell.right(), t = cell.top(), b = cell.bottom(), w = cell.width(), h = cell.height();

    if (cp >= 0x2580) {
        // Block elements: parts of the cell, in eighths and quarters, and three shades.
        const int at = int(cp - 0x2580);
        if (at == 0) rect(l, t, r, t + h / 2);                                   // upper half
        else if (at <= 8) rect(l, b - h * at / 8, r, b);                          // lower eighths, up to the whole cell
        else if (at <= 0x0F) rect(l, t, l + w * (16 - at) / 8, b);                // left eighths
        else if (at == 0x10) rect(l + w / 2, t, r, b);                            // right half
        else if (at <= 0x13) rect(l, t, r, b, 64 * (at - 0x10));                  // light, medium and dark shade
        else if (at == 0x14) rect(l, t, r, t + h / 8);                            // upper eighth
        else if (at == 0x15) rect(r - w / 8, t, r, b);                            // right eighth
        else {
            // Quadrants: upper left, upper right, lower left, lower right.
            static const quint8 quads[] = { 0b0010, 0b0001, 0b1000, 0b1011, 0b1001, 0b1110, 0b1101, 0b0100, 0b0110, 0b0111 };
            const quint8 q = quads[at - 0x16];
            const qreal mx = l + w / 2, my = t + h / 2;
            if (q & 0b1000) rect(l, t, mx, my);
            if (q & 0b0100) rect(mx, t, r, my);
            if (q & 0b0010) rect(l, my, mx, b);
            if (q & 0b0001) rect(mx, my, r, b);
        }
        return true;
    }

    // Dashed lines: so many dashes across or down the cell.
    struct Dash { char32_t cp; int count; bool down; bool thick; };
    static const Dash dashes[] = { {0x2504, 3, false, false}, {0x2505, 3, false, true}, {0x2506, 3, true, false}, {0x2507, 3, true, true},
                                   {0x2508, 4, false, false}, {0x2509, 4, false, true}, {0x250A, 4, true, false}, {0x250B, 4, true, true},
                                   {0x254C, 2, false, false}, {0x254D, 2, false, true}, {0x254E, 2, true, false}, {0x254F, 2, true, true} };
    for (const Dash &dash : dashes) {
        if (dash.cp != cp)
            continue;
        const qreal thick = dash.thick ? heavy : light;
        for (int i = 0; i < dash.count; ++i) {
            if (dash.down) {
                const qreal step = h / dash.count;
                rect(cx - thick / 2, t + i * step + step * 0.2, cx + thick / 2, t + i * step + step * 0.8);
            } else {
                const qreal step = w / dash.count;
                rect(l + i * step + step * 0.2, cy - thick / 2, l + i * step + step * 0.8, cy + thick / 2);
            }
        }
        return true;
    }

    // Double lines: two light strokes with the place of a single stroke left open between them. Toward each side
    // (left, right, up, down) there is no stroke (0), a single one (1) or a double one (3).
    if (cp >= 0x2550 && cp <= 0x256C) {
        static const char *const doubles[] = {
            "3300", "0033", "0301", "0103", "0303", "3001", "1003", "3003", "0310", "0130", "0330", "3010", "1030", "3030", "0311",
            "0133", "0333", "3011", "1033", "3033", "3301", "1103", "3303", "3310", "1130", "3330", "3311", "1133", "3333" };
        const char *stroke = doubles[cp - 0x2550];
        const int L = stroke[0] - '0', R = stroke[1] - '0', U = stroke[2] - '0', D = stroke[3] - '0';
        const bool levelDouble = L == 3 || R == 3, uprightDouble = U == 3 || D == 3;
        // The cell as five bands each way: the edge, the first of a double's strokes, the middle (a single stroke's
        // place), the second of a double's strokes, the other edge.
        const qreal xs[] = { l, cx - 1.5 * light, cx - 0.5 * light, cx + 0.5 * light, cx + 1.5 * light, r };
        const qreal ys[] = { t, cy - 1.5 * light, cy - 0.5 * light, cy + 0.5 * light, cy + 1.5 * light, b };
        bool on[5][5] = {};
        auto span = [&](int row0, int row1, int col0, int col1, bool value) {
            for (int row = row0; row <= row1; ++row)
                for (int col = col0; col <= col1; ++col)
                    on[row][col] = value;
        };
        // How far in from its edge a stroke runs, in bands: to the middle when it meets its opposite or crosses
        // single strokes; to the nearer stroke of a double it ends on; to the farther stroke of a double it turns
        // a corner with.
        auto reach = [](int opposite, bool crossDouble, bool crossThrough) { return opposite || !crossDouble ? 2 : crossThrough ? 1 : 3; };
        const int le = reach(R, uprightDouble, U && D), re = reach(L, uprightDouble, U && D);
        const int ue = reach(D, levelDouble, L && R), de = reach(U, levelDouble, L && R);
        // Doubles first, as thick strokes; then the open place inside each; then the single strokes, which are whole.
        if (L == 3) span(1, 3, 0, le, true);
        if (R == 3) span(1, 3, 4 - re, 4, true);
        if (U == 3) span(0, ue, 1, 3, true);
        if (D == 3) span(4 - de, 4, 1, 3, true);
        if (L == 3) span(2, 2, 0, 2, false);
        if (R == 3) span(2, 2, 2, 4, false);
        if (U == 3) span(0, 2, 2, 2, false);
        if (D == 3) span(2, 4, 2, 2, false);
        if (L == 1) span(2, 2, 0, le, true);
        if (R == 1) span(2, 2, 4 - re, 4, true);
        if (U == 1) span(0, ue, 2, 2, true);
        if (D == 1) span(4 - de, 4, 2, 2, true);
        for (int row = 0; row < 5; ++row) {
            for (int col = 0; col < 5; ++col) {
                if (!on[row][col])
                    continue;
                int last = col;
                while (last + 1 < 5 && on[row][last + 1])
                    ++last;
                rect(xs[col], ys[row], xs[last + 1], ys[row + 1]);
                col = last;
            }
        }
        return true;
    }

    // Round corners and slanted lines are drawn with a pen into a small picture of the cell.
    if (cp >= 0x256D && cp <= 0x2573) {
        // The picture starts on a device pixel, so its strokes fall on the same pixels as the straight strokes
        // of the cells beside it.
        const QPointF origin(std::floor(l * dpr) / dpr, std::floor(t * dpr) / dpr);
        const QSize size(qCeil((r - origin.x()) * dpr), qCeil((b - origin.y()) * dpr));
        if (size.isEmpty())
            return true;
        QImage picture(size, QImage::Format_ARGB32_Premultiplied);
        picture.fill(Qt::transparent);
        QPainter painter(&picture);
        painter.setRenderHint(QPainter::Antialiasing);
        painter.setPen(QPen(ink, light * dpr, Qt::SolidLine, Qt::FlatCap, Qt::RoundJoin));
        const qreal px = (cx - origin.x()) * dpr, py = (cy - origin.y()) * dpr, x0 = (l - origin.x()) * dpr, y0 = (t - origin.y()) * dpr;
        const qreal pw = size.width(), ph = size.height(), bend = qMin(w, h) * dpr / 2;
        QPainterPath path;
        switch (cp) {
        case 0x256D: path.moveTo(px, ph); path.lineTo(px, py + bend); path.quadTo(px, py, px + bend, py); path.lineTo(pw, py); break; // down and right
        case 0x256E: path.moveTo(px, ph); path.lineTo(px, py + bend); path.quadTo(px, py, px - bend, py); path.lineTo(x0, py); break; // down and left
        case 0x256F: path.moveTo(px, y0); path.lineTo(px, py - bend); path.quadTo(px, py, px - bend, py); path.lineTo(x0, py); break; // up and left
        case 0x2570: path.moveTo(px, y0); path.lineTo(px, py - bend); path.quadTo(px, py, px + bend, py); path.lineTo(pw, py); break; // up and right
        case 0x2571: path.moveTo(x0, ph); path.lineTo(pw, y0); break;
        case 0x2572: path.moveTo(x0, y0); path.lineTo(pw, ph); break;
        default: path.moveTo(x0, ph); path.lineTo(pw, y0); path.moveTo(x0, y0); path.lineTo(pw, ph); break;
        }
        painter.drawPath(path);
        painter.end();
        QSGImageNode *drawn = window->createImageNode();
        drawn->setTexture(window->createTextureFromImage(picture, QQuickWindow::TextureHasAlphaChannel));
        drawn->setOwnsTexture(true);
        drawn->setFiltering(QSGTexture::Nearest);
        drawn->setRect(QRectF(origin, QSizeF(size.width() / dpr, size.height() / dpr)));
        node->appendChildNode(drawn);
        return true;
    }

    // Lines: how heavy the stroke toward each side is (0 none, 1 light, 2 heavy), as left, right, up, down.
    static const char *const strokes[] = {
        "1100", "2200", "0011", "0022", nullptr, nullptr, nullptr, nullptr, nullptr, nullptr, nullptr, nullptr, // 2500
        "0101", "0201", "0102", "0202", "1001", "2001", "1002", "2002", "0110", "0210", "0120", "0220",         // 250C
        "1010", "2010", "1020", "2020", "0111", "0211", "0121", "0112", "0122", "0221", "0212", "0222",         // 2518
        "1011", "2011", "1021", "1012", "1022", "2021", "2012", "2022", "1101", "2101", "1201", "2201",         // 2524
        "1102", "2102", "1202", "2202", "1110", "2110", "1210", "2210", "1120", "2120", "1220", "2220",         // 2530
        "1111", "2111", "1211", "2211", "1121", "1112", "1122", "2121", "1221", "2112", "1212", "2221",         // 253C
        "2212", "2122", "1222", "2222" };                                                                       // 2548
    static const char *const ends[] = { "1000", "0010", "0100", "0001", "2000", "0020", "0200", "0002", "1200", "0012", "2100", "0021" }; // 2574
    const char *stroke = cp <= 0x254B ? strokes[cp - 0x2500] : cp >= 0x2574 ? ends[cp - 0x2574] : nullptr;
    if (!stroke)
        return false;
    const qreal thick[] = { 0, light, heavy };
    const qreal left = thick[stroke[0] - '0'], right = thick[stroke[1] - '0'], up = thick[stroke[2] - '0'], down = thick[stroke[3] - '0'];
    // Each stroke runs from its edge of the cell to the far side of the strokes that cross it, so corners are square
    // and whole.
    const qreal across = qMax(up, down) / 2, along = qMax(left, right) / 2;
    if (left > 0) rect(l, cy - left / 2, cx + across, cy + left / 2);
    if (right > 0) rect(cx - across, cy - right / 2, r, cy + right / 2);
    if (up > 0) rect(cx - up / 2, t, cx + up / 2, cy + along);
    if (down > 0) rect(cx - down / 2, cy - along, cx + down / 2, b);
    return true;
}

void ecto::pre_app_init()
{
    QCoreApplication::setAttribute(Qt::AA_ShareOpenGLContexts);
    // The browser panel's pages scroll smoothly, unless the person starting the app set the browser's flags
    // themselves. (Chromium's thin overlay scroll bars were tried here too; Qt's Chromium ignores that feature.)
    QByteArray browserFlags = qgetenv("QTWEBENGINE_CHROMIUM_FLAGS").trimmed();
    if (browserFlags.isEmpty())
        browserFlags = "--enable-smooth-scrolling";
    // The DevTools port is for programs on this machine that name no web page as their origin (Playwright,
    // through Ectoshell's relay). Left unset, Qt allows every origin; this allows no web page at all. It is set
    // whatever flags the app was started with, unless those name the allowed origins themselves: flags set for
    // another reason (a memory limit in the environment) must not open the port to every page.
    if (!browserFlags.contains("--remote-allow-origins"))
        browserFlags += " --remote-allow-origins=http://ectoshell.invalid";
    // The pages are composited by Chromium's software compositor, whatever the graphics card. Qt WebEngine's GPU
    // compositor can freeze the window for good where Qt has no GBM (NVIDIA's own driver; Qt then has Chromium draw
    // with Vulkan): to draw a page's frame, the thread drawing the window holds the lock of Qt's compositor list and
    // waits for Chromium's GPU thread to make the frame's picture (NativeSkiaOutputDevice::Buffer::skImage), while
    // the GPU thread, giving a new page (a tab opened) or a closed one its compositor, waits for that same lock to
    // write to it (Compositor::bind and unbind). A page playing media draws frames all the time, so opening or closing
    // a tab meanwhile was enough. The software compositor has no such wait, and it is used whatever other flags the
    // app was started with (app/checks/media_tabs.sh shows the window answering). A looping video played as smoothly
    // and used about as much processor time with it. Once Qt's own code loses the wait, GPU compositing can come back
    // where Qt has GBM, after media_tabs.sh has passed on an NVIDIA machine.
    if (!browserFlags.contains("--disable-gpu-compositing"))
        browserFlags += " --disable-gpu-compositing";
    qputenv("QTWEBENGINE_CHROMIUM_FLAGS", browserFlags);
    // Qt's video module announces itself and describes every file it opens (the Media panel's videos). Those
    // are notices, not faults; they stay out of the terminal and the journal unless the person asks for them.
    // Qt also tells the desktop's portal which app this is, by the name of its menu entry. Run from a folder with
    // no entry installed, the portal has no such app and Qt says so each time; nothing else depends on it.
    if (qEnvironmentVariableIsEmpty("QT_LOGGING_RULES"))
        QLoggingCategory::setFilterRules(QStringLiteral("qt.multimedia.ffmpeg*.info=false\nqt.qpa.services.warning=false"));
}

bool ecto::set_window_icon()
{
    // The drawings ship inside the program; each is found by its name, wherever the build put it.
    const auto drawing = [](const QString &name) {
        QDirIterator files(QStringLiteral(":/"), {name}, QDir::Files, QDirIterator::Subdirectories);
        return files.hasNext() ? QIcon(files.next()) : QIcon();
    };
    const QIcon proper = drawing(QStringLiteral("ectoshell.svg"));
    const QIcon small = drawing(QStringLiteral("ectoshell-small.svg"));
    if (proper.isNull() || proper.pixmap(QSize(64, 64)).isNull())
        return false;
    // One drawing does not serve every size: up to 24 pixels the desktop gets the bolder one made for them.
    QIcon icon;
    for (int size : {16, 22, 24, 32, 48, 64, 128, 256}) {
        const QIcon &from = size <= 24 && !small.isNull() ? small : proper;
        icon.addPixmap(from.pixmap(QSize(size, size), 1.0));
    }
    QGuiApplication::setWindowIcon(icon);
    return true;
}

bool ecto::inspector_setup()
{
    // Qt WebEngine reads every one of its resource files from one folder (web_engine_library_info.cpp, resourcesPath()):
    // the one QTWEBENGINE_RESOURCES_PATH names, or the Qt installation's own. The inspector is one file among them.
    static const QString inspector = QStringLiteral("qtwebengine_devtools_resources.pak");
    if (!qEnvironmentVariableIsEmpty("QTWEBENGINE_RESOURCES_PATH"))
        return false;
    const QString system = QLibraryInfo::path(QLibraryInfo::DataPath) + QStringLiteral("/resources");
    if (!QFileInfo::exists(system + QStringLiteral("/qtwebengine_resources.pak")) || QFileInfo::exists(system + u'/' + inspector))
        return false;
    // The copy is made for one Qt (the inspector's pages speak to the browser of the same Chromium), so it is kept by
    // the Qt version's first two numbers and used only with that Qt.
    QString own = qEnvironmentVariable("ECTOSHELL_INSPECTOR_DIR");
    if (own.isEmpty())
        own = QCoreApplication::applicationDirPath() + QStringLiteral("/../share/ectoshell/inspector");
    const QVersionNumber qt = QLibraryInfo::version();
    const QString copy = QFileInfo(QStringLiteral("%1/qt-%2.%3/%4").arg(own).arg(qt.majorVersion()).arg(qt.minorVersion()).arg(inspector)).canonicalFilePath();
    if (copy.isEmpty())
        return false;
    // A folder of links: each of the system's files under its own name, and the copy. A link that already points
    // where it should is left alone, so two Ectoshells starting together do not take the files from each other.
    const QString folder = QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation) + QStringLiteral("/ectoshell/webengine-resources");
    if (!QDir().mkpath(folder))
        return false;
    QHash<QString, QString> wanted;
    const QFileInfoList files = QDir(system).entryInfoList(QDir::Files);
    for (const QFileInfo &file : files)
        wanted.insert(file.fileName(), file.absoluteFilePath());
    wanted.insert(inspector, copy);
    const QFileInfoList there = QDir(folder).entryInfoList(QDir::Files | QDir::System | QDir::Hidden | QDir::NoDotAndDotDot);
    for (const QFileInfo &old : there) {
        if (!wanted.contains(old.fileName()))
            QFile::remove(old.absoluteFilePath());
    }
    for (auto one = wanted.constBegin(); one != wanted.constEnd(); ++one) {
        const QString link = folder + u'/' + one.key();
        if (QFileInfo(link).symLinkTarget() == one.value())
            continue;
        QFile::remove(link);
        if (!QFile::link(one.value(), link) && QFileInfo(link).symLinkTarget() != one.value())
            return false;
    }
    qputenv("QTWEBENGINE_RESOURCES_PATH", QFile::encodeName(folder));
    return true;
}

int ecto::load_fonts()
{
    int loaded = 0;
    QDirIterator files(QStringLiteral(":/"), {QStringLiteral("*.woff2"), QStringLiteral("*.ttf"), QStringLiteral("*.otf")},
                       QDir::Files, QDirIterator::Subdirectories);
    while (files.hasNext()) {
        const QString file = files.next();
        if (file.startsWith(QStringLiteral(":/qt-project.org")))
            continue;
        if (QFontDatabase::addApplicationFont(file) >= 0)
            ++loaded;
        else
            qWarning("could not load the font %s", qPrintable(file));
    }
    return loaded;
}

struct TerminalView::Private
{
    std::optional<rust::Box<ecto::TermSession>> core;
    QSocketNotifier *wake = nullptr;
    QFont font;
    QFont fonts[4]; // plain, bold, italic, bold italic
    qreal cellWidth = 8;
    qreal textTop = 0;
    bool forceFull = true;
    bool focused = false;
    // The cursor's blink: whether it blinks now, and whether it is lit at this moment of the blink.
    bool cursorBlinks = false;
    bool cursorLit = true;
    QTimer *blink = nullptr;
    bool selecting = false;
    bool reporting = false; // a press went to the program, so its drag and release do too
    int buttonsDown = 0;
    int wheelRemainder = 0;
    // The scroll bar: the last frame's place in the scrollback, in rows, and what the pointer is doing with the bar.
    quint64 scrollTotal = 0;
    quint64 scrollLen = 0;
    quint64 scrollOffset = 0;
    // The link under the pointer while Ctrl is held: its address and the cells it covers (row, column, columns).
    QString linkUrl;
    std::vector<std::array<int, 3>> linkSpans;
    QPointF linkPoint;
    bool linkWanted = false;
    std::array<quint64, 3> scrollTold = { 0, 0, 0 };
    // The blocks in view as the last frame drew them, for the window.
    QVariantList blocks;
    qreal pointerY = -1;
    bool barHover = false;
    bool barDrag = false;
    // The window's parts are all made: the terminal may start its program (see componentComplete).
    bool ready = false;
    qreal barGrab = 0; // from the thumb's top to where it is held
    // A selection drag held past the top or bottom edge scrolls on this timer (see autoscrollTick). Ghostty's own
    // front ends tick every 15 milliseconds (selection_scroll_ms in its termio thread), one row a tick.
    QTimer *autoscroll = nullptr;
    int autoscrollDirection = 0; // 0 none, 1 up, 2 down
    QPointF heldAt;
    // For hostPointer: the buttons the made-up mouse holds, and its clock.
    Qt::MouseButtons testButtons = Qt::NoButton;
    QElapsedTimer testClock;

    // The gaps asked for (mark to lines), the layout they make, what the last painted frame used, and the places
    // last told to QML.
    QMap<int, int> wanted;
    Layout layout;
    std::vector<qreal> painted;
    QVariantList places;

    // Paint timing, written on the render thread while the window's thread is held.
    quint64 frames = 0;
    // Where the program's cursor was in the last frame painted, and whether the program shows it.
    int cursorX = 0;
    int cursorY = 0;
    bool cursorShown = false;
    quint64 paintUsLast = 0;
    quint64 paintUsMax = 0;
    quint64 paintUsSum = 0;
    quint64 layouts = 0;
    quint64 runs = 0;
};

TerminalView::TerminalView(QQuickItem *parent)
    : QQuickItem(parent), d(new Private)
{
    setFlag(ItemHasContents, true);
    setAcceptedMouseButtons(Qt::LeftButton | Qt::MiddleButton | Qt::RightButton);
    // The cursor blinks as the writing box's does: at the desktop's own blink time, not at all where the desktop
    // has blinking off, only while the terminal has the keyboard, and lit the moment anything changes.
    d->blink = new QTimer(this);
    connect(d->blink, &QTimer::timeout, this, [this] {
        d->cursorLit = !d->cursorLit;
        update();
    });
    connect(QGuiApplication::clipboard(), &QClipboard::dataChanged, this, &TerminalView::clipboardChanged);
    // The window's theme changed (the desktop went light or dark): a running terminal takes the new colors, and
    // everything is drawn again.
    connect(this, &TerminalView::colorsChanged, this, [this] {
        const auto rgb = [](const QColor &c) { return quint32(c.rgb() & 0xffffff); };
        const QByteArray named = namedColorsText();
        if (d->core)
            (*d->core)->set_colors(rgb(m_foreground), rgb(m_background), rgb(m_selection), rust::Str(named.constData(), size_t(named.size())));
        d->forceFull = true;
        update();
    });
    // A program that asked for every mouse move (mode 1003) gets the moves made with no button down, which
    // reach an item only as hover events.
    setAcceptHoverEvents(true);
    setCursor(Qt::IBeamCursor);
    setActiveFocusOnTab(false);
    d->autoscroll = new QTimer(this);
    d->autoscroll->setInterval(15);
    connect(d->autoscroll, &QTimer::timeout, this, &TerminalView::autoscrollTick);
    d->testClock.start();
}

TerminalView::~TerminalView() = default;

int TerminalView::childPid() const
{
    return d->core ? (*d->core)->child() : 0;
}

qreal TerminalView::cellWidth() const
{
    return d->cellWidth;
}

QVariantList TerminalView::gapPlaces() const
{
    return d->places;
}

// The cell under a point, as the layout puts the rows. A point inside a gap is in no cell: `inGap` says so, and the
// cell named is the nearest one (the row above in the gap's upper half, the row below in its lower half), for a
// drag that passes over it. `vy` is the point's place in the terminal's own, unshifted pixels, which is what the
// terminal's selection and mouse reports count in. Outside the rows (the padding, past an edge) it is the point as
// it is, so the edges stay the view's edges.
struct TerminalView::CellHit
{
    int col;
    int row;
    qreal vy;
    bool inGap;
};

TerminalView::CellHit TerminalView::cellAt(qreal x, qreal y)
{
    if (d->layout.rowTop.size() != size_t(m_rows))
        refreshMarks();
    const Layout &layout = d->layout;
    const qreal lh = m_lineHeight;
    CellHit hit;
    hit.col = qBound(0, int((x - m_padding) / d->cellWidth), qMax(0, m_cols - 1));
    hit.inGap = false;
    const int last = qMax(0, m_rows - 1);
    if (layout.rowTop.size() != size_t(m_rows)) {
        hit.row = qBound(0, int((y - m_paddingY) / lh), last);
        hit.vy = y;
        return hit;
    }
    for (const Placed &gap : layout.placed) {
        const qreal height = gap.lines * lh;
        if (y >= gap.top && y < gap.top + height) {
            hit.inGap = true;
            const bool upper = y < gap.top + height / 2;
            hit.row = upper ? gap.row : qMin(gap.row + 1, last);
            hit.vy = m_paddingY + (gap.row + 1) * lh + (upper ? -0.5 : 0.5);
            return hit;
        }
    }
    if (y < layout.rowTop[size_t(qMin(layout.first, last))]) {
        hit.row = qMin(layout.first, last);
        hit.vy = y;
        return hit;
    }
    for (int k = layout.first; k <= last; ++k) {
        const qreal top = layout.rowTop[size_t(k)];
        if (y >= top && y < top + lh) {
            hit.row = k;
            hit.vy = m_paddingY + k * lh + (y - top);
            return hit;
        }
    }
    hit.row = last;
    hit.vy = y;
    return hit;
}

void TerminalView::refreshMarks()
{
    if (!d->core)
        return;
    rust::Vec<ecto::MarkAt> marks;
    if (!d->wanted.isEmpty())
        marks = (*d->core)->mark_places();
    Layout layout = makeLayout(m_rows, m_lineHeight, m_paddingY, d->wanted, marks);
    const bool moved = layout.rowTop != d->layout.rowTop;
    d->layout = std::move(layout);

    QVariantList places;
    for (auto it = d->wanted.cbegin(); it != d->wanted.cend(); ++it) {
        QVariantMap place;
        place[QStringLiteral("mark")] = it.key();
        place[QStringLiteral("lines")] = it.value();
        QString state = QStringLiteral("gone");
        int row = -1;
        for (const ecto::MarkAt &mark : marks) {
            if (int(mark.id) != it.key())
                continue;
            state = mark.state == 0 ? QStringLiteral("shown") : mark.state == 1 ? QStringLiteral("out") : QStringLiteral("gone");
            row = mark.state == 0 ? int(mark.row) : -1;
        }
        place[QStringLiteral("row")] = row;
        qreal top = 0;
        for (const Placed &gap : d->layout.placed) {
            if (gap.mark == it.key())
                top = gap.top;
        }
        if (state == QLatin1String("shown") && row >= m_rows)
            state = QStringLiteral("out");
        place[QStringLiteral("state")] = state;
        place[QStringLiteral("top")] = top;
        place[QStringLiteral("height")] = it.value() * qreal(m_lineHeight);
        places.append(place);
    }
    if (places != d->places) {
        d->places = places;
        Q_EMIT gapPlacesChanged();
    }
    if (moved)
        update();
}

int TerminalView::markLine(const QStringList &words, const QString &under, bool needResult, const QStringList &turnStarts,
                           const QString &turnNotUnder)
{
    if (!d->core || words.isEmpty())
        return 0;
    const QByteArray joined = words.join(QLatin1Char('\n')).toUtf8();
    const QByteArray below = under.toUtf8();
    const QByteArray starts = turnStarts.join(QLatin1Char('\n')).toUtf8();
    const QByteArray notUnder = turnNotUnder.toUtf8();
    return int((*d->core)->mark_line(rust::Str(joined.constData(), size_t(joined.size())),
                                     rust::Str(below.constData(), size_t(below.size())), needResult,
                                     rust::Str(starts.constData(), size_t(starts.size())),
                                     rust::Str(notUnder.constData(), size_t(notUnder.size()))));
}

int TerminalView::settleMark(int mark, const QVariantList &sets, const QString &under, const QVariantList &taken,
                             const QStringList &turnStarts, const QString &turnNotUnder)
{
    if (!d->core || mark <= 0)
        return 0;
    QStringList paragraphs;
    for (const QVariant &set : sets)
        paragraphs.append(set.toStringList().join(QLatin1Char('\n')));
    const QByteArray joined = paragraphs.join(QStringLiteral("\n\n")).toUtf8();
    const QByteArray below = under.toUtf8();
    const QByteArray starts = turnStarts.join(QLatin1Char('\n')).toUtf8();
    const QByteArray notUnder = turnNotUnder.toUtf8();
    rust::Vec<uint32_t> others;
    for (const QVariant &other : taken)
        others.push_back(uint32_t(other.toInt()));
    return int((*d->core)->settle_mark(uint32_t(mark), rust::Str(joined.constData(), size_t(joined.size())),
                                       rust::Str(below.constData(), size_t(below.size())),
                                       rust::Slice<const uint32_t>(others.data(), others.size()),
                                       rust::Str(starts.constData(), size_t(starts.size())),
                                       rust::Str(notUnder.constData(), size_t(notUnder.size()))));
}

void TerminalView::dropMark(int mark)
{
    if (!d->core || mark <= 0)
        return;
    (*d->core)->drop_mark(quint32(mark));
    d->wanted.remove(mark);
    refreshMarks();
    update();
}

void TerminalView::setGap(int mark, int lines)
{
    if (mark <= 0 || lines <= 0)
        return;
    d->wanted[mark] = lines;
    refreshMarks();
    update();
}

void TerminalView::clearGap(int mark)
{
    d->wanted.remove(mark);
    refreshMarks();
    update();
}

bool TerminalView::saveWindowIcon(const QString &path, int size)
{
    const QIcon icon = QGuiApplication::windowIcon();
    return !icon.isNull() && icon.pixmap(QSize(size, size), 1.0).toImage().save(path);
}

QVariantMap TerminalView::layoutFacts()
{
    refreshMarks();
    QVariantMap facts;
    QVariantList tops;
    for (qreal top : d->layout.rowTop)
        tops.append(top);
    QVariantList painted;
    for (qreal top : d->painted)
        painted.append(top);
    facts[QStringLiteral("rowTops")] = tops;
    facts[QStringLiteral("painted")] = painted;
    facts[QStringLiteral("first")] = d->layout.first;
    facts[QStringLiteral("lineHeight")] = m_lineHeight;
    facts[QStringLiteral("paddingY")] = m_paddingY;
    facts[QStringLiteral("padding")] = m_padding;
    facts[QStringLiteral("cellWidth")] = d->cellWidth;
    facts[QStringLiteral("rows")] = m_rows;
    facts[QStringLiteral("gaps")] = d->places;
    return facts;
}

void TerminalView::setProgram(const QString &program)
{
    if (m_program == program)
        return;
    m_program = program;
    Q_EMIT programChanged();
}

void TerminalView::setFontFile(const QString &file)
{
    if (m_fontFile == file)
        return;
    m_fontFile = file;
    if (isComponentComplete()) {
        setupFont();
        applySize();
    }
    Q_EMIT fontChanged();
}

void TerminalView::setFontFamily(const QString &family)
{
    if (m_fontFamily == family)
        return;
    m_fontFamily = family;
    if (isComponentComplete()) {
        setupFont();
        applySize();
    }
    Q_EMIT fontChanged();
}

void TerminalView::setFontPixelSize(int size)
{
    if (m_fontPixelSize == size)
        return;
    m_fontPixelSize = size;
    if (isComponentComplete()) {
        setupFont();
        applySize();
    }
    Q_EMIT fontChanged();
}

void TerminalView::setLineHeight(int height)
{
    if (m_lineHeight == height)
        return;
    m_lineHeight = height;
    if (isComponentComplete()) {
        setupFont();
        applySize();
    }
    Q_EMIT fontChanged();
}

void TerminalView::setPadding(int padding)
{
    if (m_padding == padding)
        return;
    m_padding = padding;
    if (isComponentComplete())
        applySize();
    Q_EMIT fontChanged();
}

void TerminalView::setPaddingY(int padding)
{
    if (m_paddingY == padding)
        return;
    m_paddingY = padding;
    if (isComponentComplete())
        applySize();
    Q_EMIT fontChanged();
}

QByteArray TerminalView::namedColorsText() const
{
    QByteArray text;
    if (m_namedColors.size() != 16)
        return text;
    for (const QColor &color : m_namedColors)
        text += QByteArray::number(quint32(color.rgb() & 0xffffff), 16) + ' ';
    return text;
}

void TerminalView::setRenderType(const QString &type)
{
    if (m_renderType == type)
        return;
    m_renderType = type;
    d->forceFull = true;
    update();
    Q_EMIT fontChanged();
}

void TerminalView::setupFont()
{
    QString family = m_fontFamily;
    if (!m_fontFile.isEmpty()) {
        const int id = QFontDatabase::addApplicationFont(m_fontFile);
        const QStringList families = id < 0 ? QStringList() : QFontDatabase::applicationFontFamilies(id);
        if (families.isEmpty())
            qWarning("TerminalView: could not load the font file %s; using %s", qPrintable(m_fontFile), qPrintable(family));
        else
            family = families.first();
    }
    QFont font(family);
    font.setPixelSize(m_fontPixelSize);
    font.setStyleHint(QFont::Monospace);
    font.setFixedPitch(true);
    font.setKerning(false);
    font.setFeature("liga", 0);
    font.setFeature("calt", 0);
    d->font = font;
    for (int i = 0; i < 4; ++i) {
        d->fonts[i] = font;
        d->fonts[i].setBold(i & 1);
        if (i & 1)
            d->fonts[i].setVariableAxis(QFont::Tag("wght"), 700); // a variable font takes its weight from this axis
        d->fonts[i].setItalic(i & 2);
    }

    const QFontMetricsF metrics(font);
    d->cellWidth = metrics.horizontalAdvance(QLatin1Char('M'));
    d->textTop = (m_lineHeight - metrics.height()) / 2.0;

    // Runs of plain text flow at the font's own advance, so that advance must equal the cell's width exactly.
    const QString probe(100, QLatin1Char('M'));
    QTextLayout layout(probe, font);
    layout.beginLayout();
    QTextLine line = layout.createLine();
    line.setLineWidth(1e9);
    layout.endLayout();
    const qreal drift = line.naturalTextWidth() - 100 * d->cellWidth;
    // Plain text flows at the font's own advance, so a font whose advance is not the cell's width would drift.
    if (qAbs(drift) > 0.5)
        qWarning("TerminalView: the font %s drifts %.2f pixels over 100 cells; text will not sit on the grid",
                 qPrintable(QFontInfo(font).family()), drift);
    d->forceFull = true;
}

void TerminalView::componentComplete()
{
    QQuickItem::componentComplete();
    setupFont();
    // The program starts a turn of the event loop later, once every part of the window is made: what the terminal
    // is started with (the settings among it) is read once, and the settings are loaded as the window's parts
    // finish, which can be after this one.
    QMetaObject::invokeMethod(this, [this] { d->ready = true; ensureCore(); }, Qt::QueuedConnection);
}

void TerminalView::ensureCore()
{
    if (d->core || !d->ready || !isComponentComplete() || width() <= 0 || height() <= 0)
        return;
    const int cols = qMax(2, int((width() - 2 * m_padding) / d->cellWidth));
    const int rows = qMax(1, int((height() - 2 * m_paddingY) / m_lineHeight));
    const QByteArray program = m_program.toUtf8();
    const QByteArray directory = m_directory.toUtf8();
    const QByteArray environment = m_environment.toUtf8();
    const auto rgb = [](const QColor &c) { return quint32(c.rgb() & 0xffffff); };
    const QByteArray named = namedColorsText();
    ecto::Start start{
        rust::Str(program.constData(), size_t(program.size())),
        rust::Str(directory.constData(), size_t(directory.size())),
        rust::Str(environment.constData(), size_t(environment.size())),
        m_shellMarks,
        m_shellPrompt,
        quint16(cols),
        quint16(rows),
        quint32(qRound(d->cellWidth)),
        quint32(m_lineHeight),
        rgb(m_foreground),
        rgb(m_background),
        rgb(m_selection),
        rust::Str(named.constData(), size_t(named.size())),
    };
    d->core.emplace(ecto::term_new(start));
    const rust::String error = (*d->core)->error();
    if (error.size() > 0) {
        qWarning("TerminalView: the terminal did not start: %s", std::string(error).c_str());
        m_exited = true;
        Q_EMIT exitedChanged();
        return;
    }
    m_cols = cols;
    m_rows = rows;
    Q_EMIT gridChanged();

    d->wake = new QSocketNotifier((*d->core)->wake_fd(), QSocketNotifier::Read, this);
    connect(d->wake, &QSocketNotifier::activated, this, [this] {
        quint64 counter = 0;
        // Empty the wake counter here, or the notifier would fire again until the next paint.
        if (::read((*d->core)->wake_fd(), &counter, sizeof counter) < 0) { /* nothing was waiting */ }
        // Title and exit are read here, not while painting: a window that is not being shown is not painted.
        const rust::String title = (*d->core)->take_title();
        const bool changed = !(title.size() == 1 && title.data()[0] == '\0');
        applyFrameState(QString::fromUtf8(title.data(), qsizetype(title.size())), changed, m_cols, m_rows, (*d->core)->exited());
        // Output moves the rows the gaps hang on. QML hears where they are now without waiting for a frame, so a
        // window that is not being painted still keeps its pictures in place.
        refreshMarks();
        refreshTail();
        update();
    });
    update();
}

void TerminalView::applySize()
{
    if (!d->core) {
        ensureCore();
        return;
    }
    const int cols = qMax(2, int((width() - 2 * m_padding) / d->cellWidth));
    const int rows = qMax(1, int((height() - 2 * m_paddingY) / m_lineHeight));
    (*d->core)->resize(quint16(cols), quint16(rows), quint32(qRound(d->cellWidth)), quint32(m_lineHeight));
    if (cols != m_cols || rows != m_rows) {
        m_cols = cols;
        m_rows = rows;
        Q_EMIT gridChanged();
    }
    d->forceFull = true;
    refreshMarks();
    update();
}

void TerminalView::geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry)
{
    QQuickItem::geometryChange(newGeometry, oldGeometry);
    if (newGeometry.size() != oldGeometry.size())
        applySize();
}

void TerminalView::applyFrameState(const QString &title, bool titleChanged, int cols, int rows, bool exited)
{
    if (titleChanged && title != m_title) {
        m_title = title;
        Q_EMIT this->titleChanged();
    }
    Q_UNUSED(cols)
    Q_UNUSED(rows)
    if (exited != m_exited) {
        m_exited = exited;
        Q_EMIT exitedChanged();
    }
}

QSGNode *TerminalView::updatePaintNode(QSGNode *oldNode, UpdatePaintNodeData *)
{
    if (!d->core)
        return oldNode;
    QElapsedTimer timer;
    timer.start();

    auto *root = static_cast<RootNode *>(oldNode);
    const bool fresh = !root;
    if (fresh) {
        root = new RootNode;
        root->ground = window()->createRectangleNode();
        root->clip = new QSGClipNode;
        root->clip->setIsRectangular(true);
        root->blocks = new QSGNode;
        root->clip->appendChildNode(root->blocks);
        root->rows = new QSGNode;
        root->cursor = window()->createRectangleNode();
        root->thumb = window()->createRectangleNode();
        root->appendChildNode(root->ground);
        root->clip->appendChildNode(root->rows);
        root->clip->appendChildNode(root->cursor);
        root->links = new QSGNode;
        root->clip->appendChildNode(root->links);
        root->appendChildNode(root->clip);
        root->appendChildNode(root->thumb);
    }

    ecto::Frame frame = (*d->core)->snapshot(fresh || d->forceFull);
    d->forceFull = false;

    root->ground->setRect(boundingRect());
    // Cut at the top padding: a row a gap pushed above it is whole lines above, never half a row.
    // Claude Code's own list is drawn where the window wants it, which is under the writing box and below this
    // item's own foot: the clip reaches down for it.
    root->clip->setClipRect(QRectF(0, m_paddingY, width(), qMax<qreal>(0, height() - m_paddingY) + (m_tailListTop >= 0 ? 4096 : 0)));
    root->ground->setColor(color(frame.bg));

    // One node per row. Rows keep their nodes between frames; only changed rows are rebuilt.
    while (root->rows->childCount() > frame.rows) {
        QSGNode *last = root->rows->lastChild();
        root->rows->removeChildNode(last);
        delete last;
    }
    while (root->rows->childCount() < frame.rows)
        root->rows->appendChildNode(new QSGTransformNode);

    // Where the gaps put the rows in this frame, from the marks read under the same lock as the rows. Each row
    // keeps its own nodes, drawn where the terminal puts it, and is moved by its node's matrix: a gap moving does
    // not rebuild a row.
    const Layout layout = makeLayout(frame.rows, m_lineHeight, m_paddingY, d->wanted, frame.marks);
    d->layout = layout;
    d->painted = layout.rowTop;
    for (int k = 0; k < frame.rows; ++k) {
        auto *rowNode = static_cast<QSGTransformNode *>(root->rows->childAtIndex(k));
        QMatrix4x4 matrix;
        // A row of the program's own prompt is not drawn: the window's writing box stands in for it.
        // Claude Code's own list under its prompt is drawn after all, moved to where the window wants it.
        // (In Claude Code's full-screen mode the list lies above the prompt, over the conversation: not drawn there either.)
        const bool listAbove = frame.tail_list_from >= 0 && frame.tail_list_from < frame.tail_from;
        const bool inTail = frame.tail_from >= 0 && k >= (listAbove ? frame.tail_list_from : frame.tail_from) && !frame.tail_drawn;
        const bool listed = inTail && !listAbove && frame.tail_list_from >= 0 && k >= frame.tail_list_from && m_tailListTop >= 0;
        const bool hidden = inTail && !listed;
        const qreal top = listed ? m_tailListTop + (k - frame.tail_list_from) * qreal(m_lineHeight) : layout.rowTop[size_t(k)];
        matrix.translate(0, hidden ? 1.0e6f : float(top - (m_paddingY + k * qreal(m_lineHeight))));
        rowNode->setMatrix(matrix);
        // What was painted, for a check: a row left undrawn is written down as -1.
        if (hidden)
            d->painted[size_t(k)] = -1;
        else if (listed)
            d->painted[size_t(k)] = top;
    }
    // QML is told where the gaps are from the GUI thread (see refreshMarks); a frame that disagrees asks for it.
    if (!d->wanted.isEmpty())
        QMetaObject::invokeMethod(this, &TerminalView::refreshMarks, Qt::QueuedConnection);
    if (frame.tail_from != m_tailFrom || frame.tail_drawn != m_tailDrawn)
        QMetaObject::invokeMethod(this, &TerminalView::refreshTail, Qt::QueuedConnection);

    const QSGTextNode::RenderType renderType = m_renderType == QLatin1String("qt") ? QSGTextNode::QtRendering
        : m_renderType == QLatin1String("curve") ? QSGTextNode::CurveRendering
                                                 : QSGTextNode::NativeRendering;
    const qreal cw = d->cellWidth;
    const qreal lh = m_lineHeight;
    QTextOption option;
    option.setWrapMode(QTextOption::NoWrap);

    // Text laid out once per frame and reused: a rule of 149 line glyphs is shaped once, not 149 times.
    struct Shaped { std::unique_ptr<QTextLayout> layout; };
    std::unordered_map<QString, Shaped> shaped;
    QString key;

    for (const ecto::RowOut &row : frame.dirty) {
        if (row.y >= root->rows->childCount())
            continue;
        QSGNode *node = root->rows->childAtIndex(row.y);
        while (QSGNode *child = node->firstChild()) {
            node->removeChildNode(child);
            delete child;
        }
        const qreal top = m_paddingY + row.y * lh;

        for (const ecto::Run &run : row.runs) {
            if (!(run.flags & RunHasBg))
                continue;
            QSGRectangleNode *ground = window()->createRectangleNode();
            ground->setRect(QRectF(m_padding + run.col * cw, top, run.cols * cw, lh));
            ground->setColor(color(run.bg));
            node->appendChildNode(ground);
        }

        QSGTextNode *text = nullptr;
        const char16_t *units = reinterpret_cast<const char16_t *>(row.text.data());
        for (const ecto::Run &run : row.runs) {
            if (run.len == 0)
                continue;
            const QString string = QString::fromUtf16(units + run.start, run.len);
            if (string.trimmed().isEmpty())
                continue; // ground only
            // A character that draws a line or a block is drawn to the cell's own edges (see boxGlyph).
            if ((run.flags & RunGrid) && string.size() == 1
                && boxGlyph(window(), node, string.at(0).unicode(), QRectF(m_padding + run.col * cw, top, run.cols * cw, lh), color(run.fg)))
                continue;
            if (!text) {
                text = window()->createTextNode();
                text->setRenderType(renderType);
                text->setColor(color(frame.fg));
            }
            key = string;
            key += QChar(0xE000 + (run.flags & (RunBold | RunItalic | RunUnderline | RunStrike)));
            key += QString::number(run.fg, 16);
            Shaped &entry = shaped[key];
            if (!entry.layout) {
                entry.layout = std::make_unique<QTextLayout>(
                    string, d->fonts[((run.flags & RunBold) ? 1 : 0) | ((run.flags & RunItalic) ? 2 : 0)]);
                QTextLayout &layout = *entry.layout;
                layout.setTextOption(option);
                QTextLayout::FormatRange range;
                range.start = 0;
                range.length = string.size();
                range.format.setForeground(color(run.fg));
                if (run.flags & RunUnderline)
                    range.format.setFontUnderline(true);
                if (run.flags & RunStrike)
                    range.format.setFontStrikeOut(true);
                layout.setFormats({range});
                layout.beginLayout();
                QTextLine line = layout.createLine();
                line.setLineWidth(1e9);
                line.setPosition(QPointF(0, 0));
                layout.endLayout();
                ++d->layouts;
            }
            text->addTextLayout(QPointF(m_padding + run.col * cw, top + d->textTop), entry.layout.get());
            ++d->runs;
        }
        if (text)
            node->appendChildNode(text);
    }

    // The cursor: a block, a bar or an underline. A window without focus shows it dimmer, and steady.
    const int flash = QGuiApplication::styleHints()->cursorFlashTime();
    const bool blinks = frame.cursor_blinking && d->focused && flash > 0;
    // (A whole frame drawn anew, as for a picture of the window, is no change of its own.)
    if (frame.cursor_x != d->cursorX || frame.cursor_y != d->cursorY || (!frame.full && !frame.dirty.empty()) || blinks != d->cursorBlinks) {
        d->cursorLit = true;
        if (blinks)
            d->blink->start(qMax(100, flash / 2));
    }
    if (!blinks)
        d->blink->stop();
    d->cursorBlinks = blinks;
    d->cursorX = frame.cursor_x;
    d->cursorY = frame.cursor_y;
    d->cursorShown = frame.cursor_visible;
    QRectF cursorRect;
    if (frame.cursor_visible && (d->cursorLit || !blinks) && !(frame.tail_from >= 0 && frame.cursor_y >= frame.tail_from)) {
        const qreal x = m_padding + frame.cursor_x * cw;
        const qreal y = frame.cursor_y < int(layout.rowTop.size()) ? layout.rowTop[size_t(frame.cursor_y)] : m_paddingY + frame.cursor_y * lh;
        if (frame.cursor_style == 0)
            cursorRect = QRectF(x, y, 2, lh);
        else if (frame.cursor_style == 2)
            cursorRect = QRectF(x, y + lh - 2, cw, 2);
        else
            cursorRect = QRectF(x, y, cw, lh);
    }
    root->cursor->setRect(cursorRect);
    root->cursor->setColor(color(frame.cursor_color, d->focused ? 150 : 70));

    // The shell's commands as blocks: under the rows, a failed command's ground and a line over each command.
    while (QSGNode *old = root->blocks->firstChild()) {
        root->blocks->removeChildNode(old);
        delete old;
    }
    QVariantList blocksNow;
    for (const ecto::BlockOut &block : frame.blocks) {
        const int firstShown = qMax(0, block.first), lastShown = qMin(int(frame.rows) - 1, block.last);
        if (lastShown < firstShown || size_t(lastShown) >= layout.rowTop.size())
            continue;
        const qreal y0 = layout.rowTop[size_t(firstShown)], y1 = layout.rowTop[size_t(lastShown)] + lh;
        const bool failed = block.state == 1 && block.code != 0;
        if (int(block.id) == m_chosenBlock) {
            QSGRectangleNode *ground = window()->createRectangleNode();
            ground->setRect(QRectF(0, y0, width(), y1 - y0));
            ground->setColor(m_blockChosen);
            root->blocks->appendChildNode(ground);
        }
        if (failed) {
            QSGRectangleNode *ground = window()->createRectangleNode();
            ground->setRect(QRectF(0, y0, width(), y1 - y0));
            ground->setColor(m_blockFailed);
            root->blocks->appendChildNode(ground);
        }
        // A line over the command, unless nothing is above it at all.
        if (block.first >= 0 && (block.first > 0 || frame.scroll_offset > 0)) {
            QSGRectangleNode *line = window()->createRectangleNode();
            line->setRect(QRectF(0, y0, width(), 1));
            line->setColor(m_blockLine);
            root->blocks->appendChildNode(line);
        }
        blocksNow.append(QVariantMap { { QStringLiteral("id"), int(block.id) }, { QStringLiteral("y"), y0 }, { QStringLiteral("height"), y1 - y0 },
                                       { QStringLiteral("headShown"), block.first >= 0 }, { QStringLiteral("running"), block.state == 0 },
                                       { QStringLiteral("failed"), failed }, { QStringLiteral("code"), block.state == 1 ? block.code : -1 },
                                       { QStringLiteral("ms"), QVariant::fromValue<qulonglong>(block.state == 0 ? 0 : block.ms) },
                                       { QStringLiteral("commandKnown"), block.command_known },
                                       { QStringLiteral("rows"), QVariantList { block.first, block.last, block.output } } });
    }
    // The prompt now waiting is parted from the command above it by the same line.
    if (frame.waiting_from >= 0 && size_t(frame.waiting_from) < layout.rowTop.size() && (frame.waiting_from > 0 || frame.scroll_offset > 0)
        && layout.rowTop[size_t(frame.waiting_from)] >= 0) {
        QSGRectangleNode *line = window()->createRectangleNode();
        line->setRect(QRectF(0, layout.rowTop[size_t(frame.waiting_from)], width(), 1));
        line->setColor(m_blockLine);
        root->blocks->appendChildNode(line);
    }
    if (blocksNow != d->blocks) {
        d->blocks = blocksNow;
        QMetaObject::invokeMethod(this, &TerminalView::blocksChanged, Qt::QueuedConnection);
    }

    // The line under the link the pointer is on. A row of it that was drawn again may hold other text now: the
    // link is looked for again where the pointer is, from the window's own thread.
    bool again = false;
    for (const ecto::RowOut &row : frame.dirty)
        for (const std::array<int, 3> &span : d->linkSpans)
            again = again || span[0] == int(row.y);
    if (again)
        QMetaObject::invokeMethod(this, [this] { lookForLink(d->linkPoint, d->linkWanted); }, Qt::QueuedConnection);
    while (QSGNode *old = root->links->firstChild()) {
        root->links->removeChildNode(old);
        delete old;
    }
    // The web address under the pointer is underlined, in the text's own ink, and nothing else about it changes:
    // no highlight, the underline alone.
    for (const std::array<int, 3> &span : d->linkSpans) {
        if (span[0] < 0 || size_t(span[0]) >= layout.rowTop.size())
            continue;
        QSGRectangleNode *line = window()->createRectangleNode();
        line->setRect(QRectF(m_padding + span[1] * cw, layout.rowTop[size_t(span[0])] + lh - 3, span[2] * cw, 1));
        line->setColor(color(frame.fg));
        root->links->appendChildNode(line);
    }

    d->scrollTotal = frame.scroll_total;
    d->scrollLen = frame.scroll_len;
    d->scrollOffset = frame.scroll_offset;
    // The thumb is the window's to draw (round ends, an ink that changes smoothly): it is told when the place in
    // the scrollback changed, from the window's own thread.
    const std::array<quint64, 3> place = { frame.scroll_total, frame.scroll_len, frame.scroll_offset };
    if (place != d->scrollTold) {
        d->scrollTold = place;
        QMetaObject::invokeMethod(this, &TerminalView::scrollChanged, Qt::QueuedConnection);
    }
    root->thumb->setRect(QRectF());

    const quint64 us = quint64(timer.nsecsElapsed() / 1000);
    ++d->frames;
    d->paintUsLast = us;
    d->paintUsMax = qMax(d->paintUsMax, us);
    d->paintUsSum += us;
    return root;
}

void TerminalView::sendKey(int key, int modifiers, const QString &text, int scanCode)
{
    if (!d->core)
        return;
    const QByteArray utf8 = text.toUtf8();
    (*d->core)->key(key, quint32(modifiers), rust::Str(utf8.constData(), size_t(utf8.size())), 1, quint32(scanCode));
}

void TerminalView::sendText(const QString &text)
{
    if (!d->core)
        return;
    const QByteArray utf8 = text.toUtf8();
    (*d->core)->write_text(rust::Str(utf8.constData(), size_t(utf8.size())));
}

void TerminalView::paste(const QString &text)
{
    if (!d->core || text.isEmpty())
        return;
    const QByteArray utf8 = text.toUtf8();
    (*d->core)->paste(rust::Str(utf8.constData(), size_t(utf8.size())));
}

// The scroll bar keeps clear of the strips at the view's right edge that take the pointer for something else: the
// seam's grip while the column is open, and the window's own edge while it is folded.
static const qreal BAR_INSET = 5;
static const qreal BAR_REACH = 16;
// The thumb keeps one width, whatever the pointer does.
static const qreal BAR_WIDTH = 6;

QRectF TerminalView::scrollThumb() const { return thumbRect(); }
bool TerminalView::scrollHover() const { return d->barHover; }
bool TerminalView::scrollHeld() const { return d->barDrag; }

QRectF TerminalView::thumbRect() const
{
    if (d->scrollTotal <= d->scrollLen || d->scrollLen == 0)
        return {};
    const qreal track = barTrack();
    const qreal size = qMin(track, qMax<qreal>(24, track * qreal(d->scrollLen) / qreal(d->scrollTotal)));
    const qreal at = (track - size) * qreal(d->scrollOffset) / qreal(d->scrollTotal - d->scrollLen);
    return QRectF(width() - BAR_INSET - BAR_WIDTH, at, BAR_WIDTH, size);
}

bool TerminalView::onBar(const QPointF &at) const
{
    return d->scrollTotal > d->scrollLen && d->scrollLen > 0 && at.x() >= width() - BAR_REACH && at.x() <= width()
        && at.y() >= 0 && at.y() <= barTrack();
}

void TerminalView::dragBarTo(qreal y)
{
    const QRectF thumb = thumbRect();
    if (thumb.isEmpty() || !d->core)
        return;
    const qreal room = barTrack() - thumb.height();
    const qreal top = qBound<qreal>(0, y - d->barGrab, room);
    const qint64 most = qint64(d->scrollTotal - d->scrollLen);
    const qint64 target = room > 0 ? qRound64(top / room * qreal(most)) : 0;
    const qint64 delta = target - qint64(d->scrollOffset);
    if (delta == 0)
        return;
    (*d->core)->scroll(int(delta));
    // The next move of the drag counts from here, whether or not a frame has been drawn in between.
    d->scrollOffset = quint64(target);
    Q_EMIT scrollChanged();
    refreshMarks();
    update();
}

// The web address under the pointer: it is marked whenever the pointer is on it, and the pointer is a hand over it
// while Ctrl is held (Ctrl and a press opens it). A point left of the view (the pointer has gone) finds none.
void TerminalView::lookForLink(const QPointF &at, bool wanted)
{
    QString url;
    std::vector<std::array<int, 3>> spans;
    d->linkPoint = at;
    d->linkWanted = wanted;
    if (at.x() >= 0 && d->core && !d->barHover) {
        const CellHit hit = cellAt(at.x(), at.y());
        if (!hit.inGap && at.x() >= m_padding) {
            const ecto::LinkOut link = (*d->core)->link_at(quint16(hit.col), quint16(hit.row));
            url = QString::fromUtf8(link.url.data(), qsizetype(link.url.size()));
            for (const ecto::LinkSpan &span : link.spans)
                spans.push_back({ int(span.row), int(span.col), int(span.cols) });
        }
    }
    if (!d->barHover)
        setCursor(url.isEmpty() || !wanted ? Qt::IBeamCursor : Qt::PointingHandCursor);
    if (url == d->linkUrl && spans == d->linkSpans)
        return;
    d->linkUrl = url;
    d->linkSpans = spans;
    update();
}

QVariantList TerminalView::blocks() const
{
    return d->blocks;
}

void TerminalView::setScrollFoot(qreal foot)
{
    foot = qMax<qreal>(0, foot);
    if (qAbs(foot - m_scrollFoot) < 0.5)
        return;
    m_scrollFoot = foot;
    Q_EMIT scrollChanged();
}

void TerminalView::setChosenBlock(int id)
{
    if (id == m_chosenBlock)
        return;
    m_chosenBlock = id;
    Q_EMIT chosenBlockChanged();
    update();
}

qreal TerminalView::pointerY() const
{
    return d->pointerY;
}

QString TerminalView::blockOutput(int id)
{
    if (!d->core || id < 0)
        return {};
    const rust::String text = (*d->core)->block_output(quint32(id));
    return QString::fromUtf8(text.data(), qsizetype(text.size()));
}

QString TerminalView::blockCommand(int id)
{
    if (!d->core || id < 0)
        return {};
    const rust::String text = (*d->core)->block_command(quint32(id));
    return QString::fromUtf8(text.data(), qsizetype(text.size()));
}

QString TerminalView::linkAt(qreal x, qreal y)
{
    if (!d->core)
        return {};
    const CellHit hit = cellAt(x, y);
    if (hit.inGap || x < m_padding)
        return {};
    const ecto::LinkOut link = (*d->core)->link_at(quint16(hit.col), quint16(hit.row));
    return QString::fromUtf8(link.url.data(), qsizetype(link.url.size()));
}

QVariantMap TerminalView::linkFacts()
{
    QVariantList spans;
    for (const std::array<int, 3> &span : d->linkSpans)
        spans.append(QVariant(QVariantList { span[0], span[1], span[2] }));
    return { { QStringLiteral("url"), d->linkUrl }, { QStringLiteral("spans"), spans }, { QStringLiteral("hand"), cursor().shape() == Qt::PointingHandCursor } };
}

QVariantMap TerminalView::scrollFacts()
{
    const QRectF thumb = thumbRect();
    return { { QStringLiteral("total"), QVariant::fromValue<qulonglong>(d->scrollTotal) }, { QStringLiteral("showing"), QVariant::fromValue<qulonglong>(d->scrollLen) },
             { QStringLiteral("above"), QVariant::fromValue<qulonglong>(d->scrollOffset) },
             { QStringLiteral("thumb"), QVariantList { thumb.x(), thumb.y(), thumb.width(), thumb.height() } },
             { QStringLiteral("hover"), d->barHover }, { QStringLiteral("held"), d->barDrag }, { QStringLiteral("width"), width() }, { QStringLiteral("height"), height() } };
}

void TerminalView::hostWheel(int notches, qreal x, qreal y)
{
    if (!window())
        return;
    const QPointF scene = mapToScene(QPointF(x, y));
    QWheelEvent event(scene, scene + QPointF(300, 200), QPoint(), QPoint(0, notches * 120), Qt::NoButton, Qt::NoModifier, Qt::NoScrollPhase, false);
    QCoreApplication::sendEvent(window(), &event);
}

void TerminalView::hostWheelIn(QWindow *target, int notches, qreal x, qreal y)
{
    if (!target)
        return;
    const QPointF scene(x, y);
    QWheelEvent event(scene, scene + QPointF(300, 200), QPoint(), QPoint(0, notches * 120), Qt::NoButton, Qt::NoModifier, Qt::NoScrollPhase, false);
    event.setTimestamp(quint64(d->testClock.elapsed()));
    QCoreApplication::sendEvent(target, &event);
}

void TerminalView::scrollLines(int delta)
{
    if (!d->core)
        return;
    (*d->core)->scroll(delta);
    refreshMarks();
}

void TerminalView::scrollToBottom()
{
    if (!d->core)
        return;
    (*d->core)->scroll_to_bottom();
    refreshMarks();
}

QString TerminalView::screenText()
{
    if (!d->core)
        return {};
    const rust::String text = (*d->core)->screen_text();
    update();
    return QString::fromUtf8(text.data(), qsizetype(text.size()));
}

QVariantMap TerminalView::stats()
{
    QVariantMap map;
    if (!d->core)
        return map;
    const ecto::Stats s = (*d->core)->stats();
    map[QStringLiteral("bytesIn")] = QVariant::fromValue<qulonglong>(s.bytes_in);
    map[QStringLiteral("snapshots")] = QVariant::fromValue<qulonglong>(s.snapshots);
    map[QStringLiteral("snapshotUsLast")] = QVariant::fromValue<qulonglong>(s.snapshot_us_last);
    map[QStringLiteral("snapshotUsMax")] = QVariant::fromValue<qulonglong>(s.snapshot_us_max);
    map[QStringLiteral("snapshotUsMean")] = QVariant::fromValue<qulonglong>(s.snapshot_us_mean);
    map[QStringLiteral("rowsBuilt")] = QVariant::fromValue<qulonglong>(s.rows_built);
    map[QStringLiteral("frames")] = QVariant::fromValue<qulonglong>(d->frames);
    map[QStringLiteral("paintUsLast")] = QVariant::fromValue<qulonglong>(d->paintUsLast);
    map[QStringLiteral("paintUsMax")] = QVariant::fromValue<qulonglong>(d->paintUsMax);
    map[QStringLiteral("paintUsMean")] = QVariant::fromValue<qulonglong>(d->frames ? d->paintUsSum / d->frames : 0);
    map[QStringLiteral("layouts")] = QVariant::fromValue<qulonglong>(d->layouts);
    map[QStringLiteral("runs")] = QVariant::fromValue<qulonglong>(d->runs);
    map[QStringLiteral("cursorX")] = d->cursorX;
    map[QStringLiteral("cursorY")] = d->cursorY;
    map[QStringLiteral("cursorShown")] = d->cursorShown;
    map[QStringLiteral("cursorBlinks")] = d->cursorBlinks;
    map[QStringLiteral("cursorLit")] = d->cursorLit;
    map[QStringLiteral("cursorFlash")] = QGuiApplication::styleHints()->cursorFlashTime();
    map[QStringLiteral("focused")] = d->focused;
    map[QStringLiteral("cols")] = m_cols;
    map[QStringLiteral("rows")] = m_rows;
    map[QStringLiteral("cellWidth")] = d->cellWidth;
    map[QStringLiteral("title")] = m_title;
    map[QStringLiteral("exited")] = m_exited;
    map[QStringLiteral("backend")] = window() ? window()->rendererInterface()->graphicsApi() : -1;
    return map;
}

void TerminalView::resetStats()
{
    d->frames = d->paintUsLast = d->paintUsMax = d->paintUsSum = d->layouts = d->runs = 0;
}

qreal TerminalView::renderOnce()
{
    // Draw one frame now and wait for it, whether or not the desktop is showing the window. Returns milliseconds
    // for the whole frame, reading the picture back included, so it overstates what a shown window pays.
    if (!window())
        return -1;
    QElapsedTimer timer;
    timer.start();
    const QImage image = window()->grabWindow();
    Q_UNUSED(image)
    return timer.nsecsElapsed() / 1e6;
}

bool TerminalView::grabOtherWindowTo(QObject *window, const QString &path)
{
    auto *other = qobject_cast<QQuickWindow *>(window);
    return other && other->grabWindow().save(path);
}

bool TerminalView::grabWindowTo(const QString &path)
{
    // A picture of this program's own window, drawn by Qt from its own scene. Nothing else on the desktop is read.
    refreshMarks();
    return window() && window()->grabWindow().save(path);
}

int TerminalView::inkIn(qreal x, qreal y, qreal w, qreal h)
{
    if (!window())
        return -1;
    const QImage picture = window()->grabWindow();
    const qreal scale = picture.width() / qMax<qreal>(1, window()->width());
    const QPointF at = mapToScene(QPointF(x, y)) * scale;
    const QRect place = QRectF(at, QSizeF(w * scale, h * scale)).toAlignedRect().intersected(picture.rect());
    int lit = 0;
    for (int py = place.top(); py <= place.bottom(); ++py)
        for (int px = place.left(); px <= place.right(); ++px)
            lit += qGray(picture.pixel(px, py)) > 110 ? 1 : 0;
    return lit;
}

QVariantMap TerminalView::inkSpan(qreal x, qreal y, qreal w, qreal h)
{
    if (!window())
        return {};
    const QImage picture = window()->grabWindow();
    const qreal scale = picture.width() / qMax<qreal>(1, window()->width());
    const QPointF at = mapToScene(QPointF(x, y)) * scale;
    // Whole pixels inside the place, so a neighbor's edge is not counted.
    const QRect place = QRect(QPoint(qCeil(at.x()), qCeil(at.y())), QPoint(qFloor(at.x() + w * scale) - 1, qFloor(at.y() + h * scale) - 1)).intersected(picture.rect());
    int lit = 0, rows = 0;
    QVector<bool> columns(qMax(0, place.width()), false);
    for (int py = place.top(); py <= place.bottom(); ++py) {
        bool any = false;
        for (int px = place.left(); px <= place.right(); ++px) {
            if (qGray(picture.pixel(px, py)) > 110) {
                ++lit;
                any = true;
                columns[px - place.left()] = true;
            }
        }
        rows += any ? 1 : 0;
    }
    return { { QStringLiteral("lit"), lit }, { QStringLiteral("rows"), rows }, { QStringLiteral("columns"), int(columns.count(true)) },
             { QStringLiteral("width"), place.width() }, { QStringLiteral("height"), place.height() } };
}

int TerminalView::windowCursor() const
{
    return window() ? int(window()->cursor().shape()) : -1;
}

QStringList TerminalView::windowColors(const QVariantList &places)
{
    QStringList colors;
    if (!window())
        return colors;
    const QImage picture = window()->grabWindow();
    const qreal scale = picture.width() / qMax<qreal>(1, window()->width());
    for (const QVariant &place : places) {
        const QVariantList at = place.toList();
        const QPoint pixel(at.size() == 2 ? qRound(at[0].toReal() * scale) : -1, at.size() == 2 ? qRound(at[1].toReal() * scale) : -1);
        colors.append(picture.rect().contains(pixel) ? picture.pixelColor(pixel).name() : QString());
    }
    return colors;
}

void TerminalView::keyPressEvent(QKeyEvent *event)
{
    if (!d->core) {
        event->ignore();
        return;
    }
    const Qt::KeyboardModifiers mods = event->modifiers() & ~Qt::KeypadModifier;
    // Ctrl+Shift+C and V are found by the character on the key, and, on a layout whose character for that key is not
    // Latin (Russian, Greek), by the key's place: the way Qt's own shortcuts are matched.
    const auto isLetter = [event](Qt::Key letter) {
        return event->key() == letter
            || (event->key() > 0x7f && ecto::physical_letter(event->nativeScanCode()) == int(letter - Qt::Key_A));
    };
    if (mods == (Qt::ControlModifier | Qt::ShiftModifier) && isLetter(Qt::Key_C)) {
        copySelection();
        event->accept();
        return;
    }
    if (mods == (Qt::ControlModifier | Qt::ShiftModifier) && isLetter(Qt::Key_V)) {
        paste(QGuiApplication::clipboard()->text());
        event->accept();
        return;
    }
    // Shortcut protection: Ctrl+C with words selected is "copy", as it is everywhere else on the desktop. The words
    // are copied and let go, and the program is not interrupted. With nothing selected the key goes to the program.
    if (m_shortcutProtection && mods == Qt::ControlModifier && isLetter(Qt::Key_C) && hasSelection()) {
        copySelection();
        (*d->core)->clear_selection();
        update();
        event->accept();
        return;
    }
    const QByteArray utf8 = event->text().toUtf8();
    (*d->core)->key(event->key(), quint32(event->modifiers()), rust::Str(utf8.constData(), size_t(utf8.size())),
                    event->isAutoRepeat() ? 2 : 1, event->nativeScanCode());
    event->accept();
}

void TerminalView::keyReleaseEvent(QKeyEvent *event)
{
    if (!d->core || event->isAutoRepeat()) {
        event->ignore();
        return;
    }
    (*d->core)->key(event->key(), quint32(event->modifiers()), rust::Str(), 0, event->nativeScanCode());
    event->accept();
}

void TerminalView::pointer(int kind, qreal x, qreal y)
{
    selectAt(kind, x, y);
}

void TerminalView::selectAt(int kind, qreal x, qreal y)
{
    if (!d->core)
        return;
    refreshMarks();
    const CellHit hit = cellAt(x, y);
    // A press in a gap belongs to no cell, so it starts nothing.
    if (kind == 0 && hit.inGap)
        return;
    const int col = hit.col;
    const int row = hit.row;
    // The terminal counts in its own, unshifted pixels (see cellAt).
    const int direction = (*d->core)->pointer(quint8(kind), quint16(col), quint16(row), x, hit.vy, quint32(qRound(d->cellWidth)),
                                              quint32(m_padding), quint32(qMax<qreal>(1, height())),
                                              quint32(QGuiApplication::styleHints()->mouseDoubleClickInterval()));
    // The gesture has no timer of its own: while the pointer is held past an edge the view ticks it, so the
    // selection goes on scrolling when the pointer is still.
    d->heldAt = QPointF(x, y);
    d->autoscrollDirection = kind == 2 ? 0 : direction;
    if (d->autoscrollDirection != 0)
        d->autoscroll->start();
    else
        d->autoscroll->stop();
}

void TerminalView::autoscrollTick()
{
    if (!d->core || d->autoscrollDirection == 0) {
        d->autoscroll->stop();
        return;
    }
    refreshMarks();
    const qreal x = d->heldAt.x();
    const CellHit hit = cellAt(x, d->heldAt.y());
    const int col = hit.col;
    const int row = hit.row;
    const qreal y = hit.vy;
    d->autoscrollDirection = (*d->core)->autoscroll_tick(quint16(col), quint16(row), x, y, quint32(qRound(d->cellWidth)),
                                                          quint32(m_padding), quint32(qMax<qreal>(1, height())));
    if (d->autoscrollDirection == 0)
        d->autoscroll->stop();
}

void TerminalView::copyText(const QString &text)
{
    m_copied = text;
    if (!m_clipboardKept)
        QGuiApplication::clipboard()->setText(text);
}

void TerminalView::hostKey(int key, int modifiers, const QString &text)
{
    hostKeyTo(window(), key, modifiers, text);
}

void TerminalView::hostCloseTo(QWindow *target)
{
    if (!target)
        return;
    QCloseEvent close;
    QCoreApplication::sendEvent(target, &close);
}

void TerminalView::hostKeyTo(QWindow *target, int key, int modifiers, const QString &text)
{
    if (!target)
        return;
    QKeyEvent press(QEvent::KeyPress, key, Qt::KeyboardModifiers(modifiers), text);
    QCoreApplication::sendEvent(target, &press);
    QKeyEvent release(QEvent::KeyRelease, key, Qt::KeyboardModifiers(modifiers), text);
    QCoreApplication::sendEvent(target, &release);
}

void TerminalView::hostPointer(int kind, qreal x, qreal y, bool fromBottom, int modifiers, int button)
{
    if (!window())
        return;
    const QPointF scene = mapToScene(QPointF(x, fromBottom ? height() + y : y));
    hostPointerIn(window(), kind, scene.x(), scene.y(), modifiers, button);
}

void TerminalView::hostPointerIn(QWindow *target, int kind, qreal x, qreal y, int modifiers, int button)
{
    if (!target)
        return;
    const QPointF scene(x, y);
    // A made-up place for the window on the screen: on Wayland a program is not told its real one either.
    const QPointF global = scene + QPointF(300, 200);
    const QEvent::Type type = kind == 1 ? QEvent::MouseButtonPress : kind == 2 ? QEvent::MouseButtonRelease : kind == 3 ? QEvent::MouseButtonDblClick : QEvent::MouseMove;
    // `button` is Qt's own number for it: 1 the primary button, 2 the secondary.
    const Qt::MouseButton pressed = button == 2 ? Qt::RightButton : Qt::LeftButton;
    if (kind == 1 || kind == 3)
        d->testButtons = pressed;
    else if (kind == 2)
        d->testButtons = Qt::NoButton;
    QMouseEvent event(type, scene, scene, global, kind == 0 ? Qt::NoButton : pressed, d->testButtons, Qt::KeyboardModifiers(modifiers),
                      QPointingDevice::primaryPointingDevice());
    event.setTimestamp(quint64(d->testClock.elapsed()));
    QCoreApplication::sendEvent(target, &event);
}

QString TerminalView::selectionText()
{
    if (!d->core)
        return {};
    const rust::String text = (*d->core)->selection_text();
    return QString::fromUtf8(text.data(), qsizetype(text.size()));
}

void TerminalView::setTailKind(const QString &kind)
{
    if (m_tailKind == kind)
        return;
    m_tailKind = kind;
    Q_EMIT tailKindChanged();
    refreshTail();
    update();
}

bool TerminalView::fullScreenProgram() const
{
    return d->core && (*d->core)->alternate_screen();
}

void TerminalView::setTailListTop(qreal top)
{
    if (qAbs(m_tailListTop - top) < 0.01)
        return;
    m_tailListTop = top;
    Q_EMIT tailListTopChanged();
    update();
}

void TerminalView::refreshTail()
{
    int from = -1, until = -1, listFrom = -1;
    QString text, line, remote;
    QStringList list;
    bool lineKnown = false, drawn = false;
    if (d->core) {
        const quint8 kind = m_tailKind == QLatin1String("shell") ? 1 : m_tailKind == QLatin1String("claude") ? 2 : m_tailKind == QLatin1String("asking") ? 3 : 0;
        (*d->core)->look_for_tail(kind);
        if (kind != 0) {
            const ecto::TailOut tail = (*d->core)->tail();
            from = tail.from;
            until = tail.until;
            listFrom = tail.list_from;
            text = QString::fromUtf8(tail.text.data(), qsizetype(tail.text.size()));
            line = QString::fromUtf8(tail.line.data(), qsizetype(tail.line.size()));
            lineKnown = tail.line_known;
            drawn = tail.drawn;
            remote = QString::fromUtf8(tail.remote.data(), qsizetype(tail.remote.size()));
            for (const rust::String &row : tail.list)
                list.append(QString::fromUtf8(row.data(), qsizetype(row.size())));
        }
    }
    if (from == m_tailFrom && until == m_tailUntil && listFrom == m_tailListFrom && text == m_tailText && line == m_tailLine && lineKnown == m_tailLineKnown && list == m_tailList
        && drawn == m_tailDrawn && remote == m_tailRemote)
        return;
    m_tailDrawn = drawn;
    m_tailRemote = remote;
    m_tailFrom = from;
    m_tailUntil = until;
    m_tailListFrom = listFrom;
    m_tailList = list;
    m_tailText = text;
    m_tailLine = line;
    m_tailLineKnown = lineKnown;
    Q_EMIT tailChanged();
    update();
}

void TerminalView::pasteClipboard()
{
    paste(QGuiApplication::clipboard()->text());
}

namespace {
// The kinds of picture Claude Code takes.
bool isPictureFile(const QString &path)
{
    static const QStringList kinds = {QStringLiteral("png"), QStringLiteral("jpg"), QStringLiteral("jpeg"), QStringLiteral("gif"), QStringLiteral("webp")};
    const QFileInfo info(path);
    return info.isFile() && kinds.contains(info.suffix().toLower()) && !QImageReader::imageFormat(path).isEmpty();
}

// Where a copied picture is saved: `pasted` in the app's cache folder, or the folder `ECTO_PASTED_DIR` names.
QString pastedFolder()
{
    const QByteArray named = qgetenv("ECTO_PASTED_DIR");
    return named.isEmpty() ? QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + QStringLiteral("/pasted") : QString::fromLocal8Bit(named);
}

// The picture files copied.
QStringList pictureFilesIn(const QMimeData *mime)
{
    QStringList files;
    if (mime && mime->hasUrls())
        for (const QUrl &url : mime->urls())
            if (url.isLocalFile() && isPictureFile(url.toLocalFile()))
                files.append(url.toLocalFile());
    return files;
}

// Whether what was copied is a picture's own pixels, and no words or files with them.
bool holdsPixels(const QMimeData *mime)
{
    return mime && mime->hasImage() && !mime->hasUrls() && mime->text().trimmed().isEmpty();
}

QStringList picturesIn(const QMimeData *mime)
{
    const QStringList files = pictureFilesIn(mime);
    if (!files.isEmpty() || !holdsPixels(mime))
        return files;
    const QImage picture = qvariant_cast<QImage>(mime->imageData());
    if (picture.isNull())
        return {};
    QDir folder(pastedFolder());
    if (!folder.mkpath(QStringLiteral(".")))
        return {};
    // Pictures pasted more than a week ago are let go.
    const QDateTime old = QDateTime::currentDateTime().addDays(-7);
    for (const QFileInfo &kept : folder.entryInfoList({QStringLiteral("pasted-*.png")}, QDir::Files))
        if (kept.lastModified() < old)
            QFile::remove(kept.absoluteFilePath());
    const QString stamp = QDateTime::currentDateTime().toString(QStringLiteral("yyyyMMdd-HHmmss"));
    QString path;
    for (int n = 1; n < 1000; ++n) {
        path = folder.absoluteFilePath(QStringLiteral("pasted-%1-%2.png").arg(stamp).arg(n));
        if (!QFileInfo::exists(path))
            break;
    }
    return picture.save(path, "PNG") ? QStringList{path} : QStringList{};
}
}

QStringList TerminalView::clipboardPictures()
{
    return picturesIn(QGuiApplication::clipboard()->mimeData());
}

bool TerminalView::clipboardHasPicture() const
{
    const QMimeData *mime = QGuiApplication::clipboard()->mimeData();
    return !pictureFilesIn(mime).isEmpty() || holdsPixels(mime);
}

QStringList TerminalView::picturesAsIfCopied(const QString &file, bool asFile)
{
    QMimeData mime;
    if (asFile)
        mime.setUrls({QUrl::fromLocalFile(file)});
    else
        mime.setImageData(QImage(file));
    return picturesIn(&mime);
}

QStringList TerminalView::localFiles(const QVariantList &urls) const
{
    QStringList files;
    for (const QVariant &each : urls) {
        const QUrl url = each.toUrl();
        if (url.isLocalFile() && !url.toLocalFile().isEmpty())
            files.append(url.toLocalFile());
    }
    return files;
}

QStringList TerminalView::pictureFiles(const QStringList &files) const
{
    QStringList pictures;
    for (const QString &file : files)
        if (isPictureFile(file))
            pictures.append(file);
    return pictures;
}

bool TerminalView::hasSelection()
{
    return !selectionText().isEmpty();
}

void TerminalView::copySelection()
{
    const QString text = selectionText();
    if (!text.isEmpty())
        copyText(text);
}

bool TerminalView::reportMouse(int action, int button, Qt::KeyboardModifiers modifiers, const QPointF &at)
{
    // A program that asked for the mouse gets it. Holding Shift keeps the mouse for selecting, as terminals do.
    if (!d->core || (modifiers & Qt::ShiftModifier) || !(*d->core)->mouse_tracking())
        return false;
    refreshMarks();
    const CellHit hit = cellAt(at.x(), at.y());
    // A press, or a move with no button, over a gap is over no cell: the program is not told, and nothing else
    // takes it either. A drag, a release and the wheel go to the nearest cell.
    if (hit.inGap && ((action == 0 && button <= 3) || (action == 2 && button == 0)))
        return true;
    (*d->core)->mouse(quint8(action), quint8(button), quint32(modifiers), float(at.x()), float(hit.vy), quint32(width()),
                      quint32(height()), quint32(qRound(d->cellWidth)), quint32(m_lineHeight), quint32(m_padding),
                      quint32(m_paddingY), d->buttonsDown != 0);
    return true;
}

static int mouseButtonCode(Qt::MouseButton button)
{
    return button == Qt::LeftButton ? 1 : button == Qt::RightButton ? 2 : button == Qt::MiddleButton ? 3 : 0;
}

void TerminalView::mousePressEvent(QMouseEvent *event)
{
    if (m_takesKeys)
        forceActiveFocus(Qt::MouseFocusReason);
    event->accept();
    if (event->button() == Qt::LeftButton && onBar(event->position())) {
        // A press on the thumb holds it where it was pressed; a press on the bar above or below it brings the
        // thumb's middle there, and the drag goes on from that.
        const QRectF thumb = thumbRect();
        const qreal y = event->position().y();
        d->barDrag = true;
        Q_EMIT scrollChanged();
        if (y >= thumb.top() && y <= thumb.bottom()) {
            d->barGrab = y - thumb.top();
        } else {
            d->barGrab = thumb.height() / 2;
            dragBarTo(y);
        }
        update();
        return;
    }
    if (d->core) {
        refreshMarks();
        // A press in a gap belongs to no cell. (Pictures drawn there take their own presses before this.)
        if (cellAt(event->position().x(), event->position().y()).inGap)
            return;
    }
    // Ctrl and a press on a web address opens it, and selects nothing.
    if (event->button() == Qt::LeftButton && (event->modifiers() & Qt::ControlModifier)) {
        const QString url = linkAt(event->position().x(), event->position().y());
        if (!url.isEmpty()) {
            Q_EMIT linkAsked(url);
            return;
        }
    }
    d->buttonsDown |= int(event->button());
    if (reportMouse(0, mouseButtonCode(event->button()), event->modifiers(), event->position())) {
        d->reporting = true;
        return;
    }
    if (event->button() == Qt::RightButton) {
        // The window draws a menu here (copy, paste).
        Q_EMIT menuAsked(event->position().x(), event->position().y());
        return;
    }
    if (event->button() == Qt::MiddleButton) {
        // The middle button pastes what was last selected, as terminals on Linux do.
        QClipboard *clipboard = QGuiApplication::clipboard();
        const QString words = clipboard->text(clipboard->supportsSelection() ? QClipboard::Selection : QClipboard::Clipboard);
        // While the window's writing box is the place to type, the words go there and not to the program.
        if (m_takesKeys)
            paste(words);
        else
            Q_EMIT pasteAsked(words);
    } else if (event->button() == Qt::LeftButton) {
        d->selecting = true;
        selectAt(0, event->position().x(), event->position().y());
    }
}

void TerminalView::mouseDoubleClickEvent(QMouseEvent *event)
{
    // The second click of a double click arrives as a press and then this event (a Qt Quick item gets both). The
    // press was counted when it came; counting this event as another press made a double click a triple one, and
    // told a program that asked for the mouse of two presses.
    event->accept();
}

void TerminalView::mouseMoveEvent(QMouseEvent *event)
{
    event->accept();
    if (d->barDrag) {
        dragBarTo(event->position().y());
        return;
    }
    if (d->reporting) {
        const Qt::MouseButton held = (event->buttons() & Qt::LeftButton) ? Qt::LeftButton
            : (event->buttons() & Qt::MiddleButton) ? Qt::MiddleButton
            : (event->buttons() & Qt::RightButton) ? Qt::RightButton : Qt::NoButton;
        reportMouse(2, mouseButtonCode(held), event->modifiers(), event->position());
    } else if (d->selecting) {
        selectAt(1, event->position().x(), event->position().y());
    }
}

void TerminalView::hoverEnterEvent(QHoverEvent *event)
{
    hoverMoveEvent(event);
}

void TerminalView::hoverMoveEvent(QHoverEvent *event)
{
    // Moves made with a button held come as mouse moves. These are the ones with none, which a program hears about
    // only in any-motion mode (the terminal's mouse encoder drops them otherwise).
    event->accept();
    // Where the pointer is, to the row, for the window (a block's buttons show under it).
    const qreal rowY = std::floor(event->position().y() / qMax(1, m_lineHeight)) * m_lineHeight;
    if (rowY != d->pointerY) {
        d->pointerY = rowY;
        Q_EMIT pointerMoved();
    }
    // Over the scroll bar the pointer is an arrow; the program is not told of moves there.
    const bool over = onBar(event->position());
    if (over != d->barHover) {
        d->barHover = over;
        Q_EMIT scrollChanged();
        setCursor(over ? Qt::ArrowCursor : Qt::IBeamCursor);
        update();
    }
    if (over) {
        lookForLink(QPointF(-1, -1), false);
        return;
    }
    lookForLink(event->position(), event->modifiers() & Qt::ControlModifier);
    if (d->buttonsDown == 0)
        reportMouse(2, 0, event->modifiers(), event->position());
}

void TerminalView::hoverLeaveEvent(QHoverEvent *event)
{
    event->accept();
    lookForLink(QPointF(-1, -1), false);
    if (d->pointerY >= 0) {
        d->pointerY = -1;
        Q_EMIT pointerMoved();
    }
    if (d->barHover) {
        d->barHover = false;
        Q_EMIT scrollChanged();
        setCursor(Qt::IBeamCursor);
        update();
    }
}

void TerminalView::mouseUngrabEvent()
{
    // The window took the mouse away mid-drag (a pop-up, a lost focus): the drag ends where it was.
    if (d->barDrag) {
        d->barDrag = false;
        Q_EMIT scrollChanged();
        update();
    }
    if (d->selecting) {
        d->selecting = false;
        selectAt(2, d->heldAt.x(), d->heldAt.y());
    }
    d->autoscroll->stop();
    d->autoscrollDirection = 0;
}

void TerminalView::mouseReleaseEvent(QMouseEvent *event)
{
    event->accept();
    d->buttonsDown &= ~int(event->button());
    if (d->barDrag && event->button() == Qt::LeftButton) {
        d->barDrag = false;
        Q_EMIT scrollChanged();
        update();
        return;
    }
    if (d->reporting) {
        reportMouse(1, mouseButtonCode(event->button()), event->modifiers(), event->position());
        d->reporting = d->buttonsDown != 0;
        return;
    }
    if (d->selecting && event->button() == Qt::LeftButton) {
        d->selecting = false;
        selectAt(2, event->position().x(), event->position().y());
        // What is selected goes to the desktop's selection, so a middle press can paste it anywhere.
        QClipboard *clipboard = QGuiApplication::clipboard();
        const QString text = selectionText();
        if (!text.isEmpty() && clipboard->supportsSelection())
            clipboard->setText(text, QClipboard::Selection);
        if (text.isEmpty())
            Q_EMIT plainPress(event->position().y());
    }
}

void TerminalView::wheel(int notches, int modifiers, qreal x, qreal y)
{
    if (!d->core || notches == 0)
        return;
    const bool up = notches > 0;
    for (int i = 0; i < qAbs(notches); ++i) {
        // First the program that asked for the mouse; then a full-screen program, which gets arrow keys because it
        // has no scrollback of ours to move; then our own scrollback, three rows a notch.
        if (reportMouse(0, up ? 4 : 5, Qt::KeyboardModifiers(modifiers), QPointF(x, y)))
            continue;
        if ((*d->core)->alternate_screen()) {
            for (int line = 0; line < 3; ++line)
                (*d->core)->key(up ? Qt::Key_Up : Qt::Key_Down, 0, rust::Str(), 1, 0);
        } else {
            (*d->core)->scroll(up ? -3 : 3);
            refreshMarks();
        }
    }
}

void TerminalView::wheelEvent(QWheelEvent *event)
{
    d->wheelRemainder += event->angleDelta().y();
    const int notches = d->wheelRemainder / 120;
    d->wheelRemainder -= notches * 120;
    wheel(notches, int(event->modifiers()), event->position().x(), event->position().y());
    event->accept();
}

void TerminalView::focusInEvent(QFocusEvent *event)
{
    QQuickItem::focusInEvent(event);
    d->focused = true;
    if (d->core)
        (*d->core)->focus(true);
    update();
}

void TerminalView::focusOutEvent(QFocusEvent *event)
{
    QQuickItem::focusOutEvent(event);
    d->focused = false;
    if (d->core)
        (*d->core)->focus(false);
    update();
}
