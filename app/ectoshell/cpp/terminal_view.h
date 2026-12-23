#pragma once

#include <QtCore/QStringList>
#include <QtCore/QVariantMap>
#include <QtGui/QColor>
#include <QtGui/QFont>
#include <QtGui/QWindow>
#include <QtQml/qqmlregistration.h>
#include <QtQuick/QQuickItem>

#include <memory>

// The terminal's view: draws the rows the Rust core hands over, through Qt Quick's scene graph, and passes keys,
// the wheel and size changes back. It holds no terminal logic.
class TerminalView : public QQuickItem
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QString program READ program WRITE setProgram NOTIFY programChanged)
    Q_PROPERTY(QString directory MEMBER m_directory NOTIFY programChanged)
    // Variables to set for the program, one NAME=value on each line. Read once, when the terminal starts.
    Q_PROPERTY(QString environment MEMBER m_environment NOTIFY programChanged)
    // Whether the person's own shell is set up to mark its commands, so they show as blocks. Read once, when the
    // terminal starts.
    Q_PROPERTY(bool shellMarks MEMBER m_shellMarks NOTIFY programChanged)
    // Shortcut protection: with words selected here, Ctrl+C copies them and lets the selection go, and is not
    // sent to the program as its interrupt.
    Q_PROPERTY(bool shortcutProtection MEMBER m_shortcutProtection NOTIFY programChanged)
    // Copies are kept (see lastCopied) and never reach the desktop's clipboard: a check must not change what
    // the person has copied.
    Q_PROPERTY(bool clipboardKept MEMBER m_clipboardKept NOTIFY programChanged)
    // Whether that shell gets Ectoshell's own prompt (see shell/ectoshell.bash). Read once, when the terminal starts.
    Q_PROPERTY(bool shellPrompt MEMBER m_shellPrompt NOTIFY programChanged)
    Q_PROPERTY(QColor foreground MEMBER m_foreground NOTIFY colorsChanged)
    Q_PROPERTY(QColor background MEMBER m_background NOTIFY colorsChanged)
    Q_PROPERTY(QColor selection MEMBER m_selection NOTIFY colorsChanged)
    // The sixteen colors programs name (red, green and the rest), in the terminal's order; fewer leaves the
    // terminal library's own.
    Q_PROPERTY(QList<QColor> namedColors MEMBER m_namedColors NOTIFY colorsChanged)
    // The shell's commands as blocks (see ecto_term::blocks): the ground of a command that failed, and the line
    // that parts one command from the one above it.
    Q_PROPERTY(QColor blockFailed MEMBER m_blockFailed NOTIFY colorsChanged)
    Q_PROPERTY(QColor blockLine MEMBER m_blockLine NOTIFY colorsChanged)
    // The block the person chose (its id, or -1) and the ground it is given.
    Q_PROPERTY(QColor blockChosen MEMBER m_blockChosen NOTIFY colorsChanged)
    Q_PROPERTY(int chosenBlock READ chosenBlock WRITE setChosenBlock NOTIFY chosenBlockChanged)
    // The blocks with a row in view, for the window to dress: a list of {id, y, height, headShown (its first row is
    // in view), running, failed, code (-1 when the shell said none), ms, commandKnown}, in this item's own pixels.
    Q_PROPERTY(QVariantList blocks READ blocks NOTIFY blocksChanged)
    // How far down the view the pointer is, in pixels, to the row; below zero while it is not over the view. The
    // window shows a block's buttons by it (nothing may lie over the view to watch the pointer: the view itself
    // needs every move of it).
    Q_PROPERTY(qreal pointerY READ pointerY NOTIFY pointerMoved)
    Q_PROPERTY(QString fontFile READ fontFile WRITE setFontFile NOTIFY fontChanged)
    Q_PROPERTY(QString fontFamily READ fontFamily WRITE setFontFamily NOTIFY fontChanged)
    Q_PROPERTY(int fontPixelSize READ fontPixelSize WRITE setFontPixelSize NOTIFY fontChanged)
    Q_PROPERTY(int lineHeight READ lineHeight WRITE setLineHeight NOTIFY fontChanged)
    Q_PROPERTY(int padding READ padding WRITE setPadding NOTIFY fontChanged)
    Q_PROPERTY(int paddingY READ paddingY WRITE setPaddingY NOTIFY fontChanged)
    Q_PROPERTY(QString renderType READ renderType WRITE setRenderType NOTIFY fontChanged)
    Q_PROPERTY(QString title READ title NOTIFY titleChanged)
    Q_PROPERTY(int cols READ cols NOTIFY gridChanged)
    Q_PROPERTY(int rows READ rows NOTIFY gridChanged)
    Q_PROPERTY(bool exited READ exited NOTIFY exitedChanged)
    // The process id of the terminal's first program (the shell); 0 until it has started.
    Q_PROPERTY(int childPid READ childPid NOTIFY gridChanged)
    // The width of one cell, in the view's pixels.
    Q_PROPERTY(qreal cellWidth READ cellWidth NOTIFY fontChanged)
    // The gaps the view is making (see setGap), each where it is now in the view's pixels: a list of {mark, state,
    // row, top, height, lines}. `state` is "shown" (the gap is in view at `top`), "out" (its row is not in view)
    // or "gone" (its row was erased, and the caller should drop the mark).
    Q_PROPERTY(QVariantList gapPlaces READ gapPlaces NOTIFY gapPlacesChanged)
    // The program's own prompt at the bottom of the screen, which the window's writing box stands in for. `tailKind`
    // says whose to look for: "" for none, "shell" (the shell's prompt line), "claude" (Claude Code's prompt box)
    // or "asking" (Claude Code's own question about a tool). While one is found its rows are not drawn;
    // `tailHeight` is how tall they are, so the view can be laid out with them under the box, and `tailText` is
    // what they said that the box should carry (a shell's prompt words, Claude Code's footer line).
    Q_PROPERTY(QString tailKind READ tailKind WRITE setTailKind NOTIFY tailKindChanged)
    Q_PROPERTY(bool tailFound READ tailFound NOTIFY tailChanged)
    // The first row of the prompt that is not drawn, counted from the top of the screen; -1 for none.
    Q_PROPERTY(int tailRow READ tailRow NOTIFY tailChanged)
    Q_PROPERTY(qreal tailHeight READ tailHeight NOTIFY tailChanged)
    Q_PROPERTY(QString tailText READ tailText NOTIFY tailChanged)
    // The box types into the program as the person writes, so the program's own helps answer. `tailLine` is what
    // the program's own line holds up to its cursor (`tailLineKnown` when that could be read). Claude Code's own
    // list under its prompt box (commands, files) is drawn after all: `tailListHeight` is how tall it is, and
    // `tailListTop` is where the window wants its first row, in this item's own pixels (below zero: not drawn).
    Q_PROPERTY(QString tailLine READ tailLine NOTIFY tailChanged)
    Q_PROPERTY(bool tailLineKnown READ tailLineKnown NOTIFY tailChanged)
    // Claude Code's mark for Remote Control under its prompt box, in its own word: "active", "connecting",
    // "reconnecting" or "failed"; empty when the screen shows no mark.
    Q_PROPERTY(QString tailRemote READ tailRemote NOTIFY tailChanged)
    // The scroll bar's thumb, in this item's own pixels (no size while there is nothing to scroll back to), and
    // whether the pointer is on the bar or holds the thumb. The window draws the thumb from these.
    Q_PROPERTY(QRectF scrollThumb READ scrollThumb NOTIFY scrollChanged)
    // How much of the view's foot the scroll bar keeps clear of: the writing box lies over it there, and the
    // bar ends above the box.
    Q_PROPERTY(qreal scrollFoot READ scrollFoot WRITE setScrollFoot NOTIFY scrollChanged)
    Q_PROPERTY(bool scrollHover READ scrollHover NOTIFY scrollChanged)
    Q_PROPERTY(bool scrollHeld READ scrollHeld NOTIFY scrollChanged)
    Q_PROPERTY(qreal tailListHeight READ tailListHeight NOTIFY tailChanged)
    // The words of that list's rows, top to bottom: the window shows them as the menu of its writing box.
    Q_PROPERTY(QStringList tailList READ tailList NOTIFY tailChanged)
    Q_PROPERTY(qreal tailListTop READ tailListTop WRITE setTailListTop NOTIFY tailListTopChanged)
    // Whether a press on the terminal takes the keyboard. Off while the writing box is the place to type.
    Q_PROPERTY(bool takesKeys MEMBER m_takesKeys NOTIFY takesKeysChanged)

public:
    explicit TerminalView(QQuickItem *parent = nullptr);
    ~TerminalView() override;

    QString program() const { return m_program; }
    void setProgram(const QString &program);
    QString fontFile() const { return m_fontFile; }
    void setFontFile(const QString &file);
    QString fontFamily() const { return m_fontFamily; }
    void setFontFamily(const QString &family);
    int fontPixelSize() const { return m_fontPixelSize; }
    void setFontPixelSize(int size);
    int lineHeight() const { return m_lineHeight; }
    void setLineHeight(int height);
    int padding() const { return m_padding; }
    void setPadding(int padding);
    int paddingY() const { return m_paddingY; }
    void setPaddingY(int padding);
    QString renderType() const { return m_renderType; }
    void setRenderType(const QString &type);
    QString title() const { return m_title; }
    int cols() const { return m_cols; }
    int rows() const { return m_rows; }
    bool exited() const { return m_exited; }
    int childPid() const;
    qreal cellWidth() const;
    QVariantList gapPlaces() const;
    QString tailKind() const { return m_tailKind; }
    void setTailKind(const QString &kind);
    bool tailFound() const { return m_tailFrom >= 0; }
    int tailRow() const { return m_tailFrom; }
    // (Rows that stay drawn take no room from under the box.)
    qreal tailHeight() const { return m_tailFrom >= 0 && !m_tailDrawn ? (m_tailUntil - m_tailFrom + 1) * qreal(m_lineHeight) : 0; }
    QString tailText() const { return m_tailText; }
    QString tailLine() const { return m_tailLine; }
    bool tailLineKnown() const { return m_tailLineKnown; }
    QString tailRemote() const { return m_tailRemote; }
    qreal tailListHeight() const
    {
        // (Claude Code's full-screen mode draws the list above the prompt: it ends where the prompt starts.)
        const int end = m_tailListFrom < m_tailFrom ? m_tailFrom : m_tailUntil + 1;
        return m_tailListFrom >= 0 ? (end - m_tailListFrom) * qreal(m_lineHeight) : 0;
    }
    qreal tailListTop() const { return m_tailListTop; }
    QStringList tailList() const { return m_tailList; }
    QVariantList blocks() const;
    qreal pointerY() const;
    int chosenBlock() const { return m_chosenBlock; }
    qreal scrollFoot() const { return m_scrollFoot; }
    void setScrollFoot(qreal foot);
    void setChosenBlock(int id);
    QRectF scrollThumb() const;
    bool scrollHover() const;
    bool scrollHeld() const;
    void setTailListTop(qreal top);
    // Read the prompt from the screen as it stands. The view does this itself after output; a caller may ask too.
    Q_INVOKABLE void refreshTail();
    // Whether the program in front has the whole screen (the alternate screen), with no scrollback of the terminal's to move.
    Q_INVOKABLE bool fullScreenProgram() const;
    // Put what is on the clipboard into the program, as a paste.
    Q_INVOKABLE void pasteClipboard();
    // The pictures on the clipboard, as files. A copied picture (a screenshot, "Copy image" in a browser) is saved
    // as a PNG in the app's own cache folder; copied picture files are named as they are. Empty when the clipboard
    // holds no picture, or holds words as well (a spreadsheet's cells come with a picture of themselves).
    Q_INVOKABLE QStringList clipboardPictures();
    // Whether `clipboardPictures` would give any, without saving anything.
    Q_PROPERTY(bool clipboardHasPicture READ clipboardHasPicture NOTIFY clipboardChanged)
    bool clipboardHasPicture() const;
    // For checks, which never touch the person's clipboard: the same reading of a picture as if it had been
    // copied, as its pixels (`asFile` false) or as the file itself (true).
    Q_INVOKABLE QStringList picturesAsIfCopied(const QString &file, bool asFile);
    // The files a drop carries, as paths, in the order given: the addresses of files on this computer, with their
    // percent escapes read. Addresses of anything else are left out.
    Q_INVOKABLE QStringList localFiles(const QVariantList &urls) const;
    // Those of the files that Claude Code takes as pictures, in the order given.
    Q_INVOKABLE QStringList pictureFiles(const QStringList &files) const;
    Q_INVOKABLE bool hasSelection();

    // For the test driver: the same paths real keys and pastes take.
    // `scanCode` is the key's native scan code (0 for a key with none, which then goes by its character).
    Q_INVOKABLE void sendKey(int key, int modifiers, const QString &text, int scanCode = 0);
    Q_INVOKABLE void sendText(const QString &text);
    Q_INVOKABLE void paste(const QString &text);
    Q_INVOKABLE void scrollLines(int delta);
    // Back to the newest lines, as a key typed into the program does.
    Q_INVOKABLE void scrollToBottom();
    Q_INVOKABLE QString screenText();
    Q_INVOKABLE QVariantMap stats();
    Q_INVOKABLE bool grabWindowTo(const QString &path);
    // For a check: a picture of another of the app's windows (the settings' own), drawn by Qt from its scene.
    Q_INVOKABLE bool grabOtherWindowTo(QObject *window, const QString &path);
    // How many pixels of the window's own picture are lit (drawn in something much lighter than the ground) in a
    // place given in this item's own pixels, which may reach outside it. For checks: is something really drawn there.
    Q_INVOKABLE int inkIn(qreal x, qreal y, qreal w, qreal h);
    // The same place, measured: how many of its pixels are lit, how many of its pixel rows and pixel columns hold
    // a lit pixel, and its size in pixels. For checks: is a line whole from edge to edge.
    Q_INVOKABLE QVariantMap inkSpan(qreal x, qreal y, qreal w, qreal h);
    // The color of the window's own picture at each place in the window ([x, y] pairs), as "#rrggbb"; for a check.
    Q_INVOKABLE QStringList windowColors(const QVariantList &places);
    // The shape the window gives the pointer now (Qt's own number for it: 0 an arrow, 4 a text bar, 13 a hand),
    // as the last pointer move left it; for a check.
    Q_INVOKABLE int windowCursor() const;
    // Saves the icon the app's windows carry, drawn at `size` pixels, as a PNG: what the desktop is handed. For checks.
    Q_INVOKABLE bool saveWindowIcon(const QString &path, int size);
    // The same path the mouse takes: kind 0 press, 1 drag, 2 release, at a point in the view's pixels.
    Q_INVOKABLE void pointer(int kind, qreal x, qreal y);
    // Real mouse events through the window, as the desktop would deliver them: kind 0 moves the pointer (a drag while
    // the left button is held), 1 presses the left button, 2 lets go. With `fromBottom`, `y` counts from the view's
    // bottom edge (so a point past the edge can be named whatever the view's size).
    Q_INVOKABLE void hostPointer(int kind, qreal x, qreal y, bool fromBottom = false, int modifiers = 0, int button = 1);
    // The same at a place in the scene of another window of the app (the full screen window), in that window's pixels.
    Q_INVOKABLE void hostPointerIn(QWindow *target, int kind, qreal x, qreal y, int modifiers = 0, int button = 1);
    // Puts words on the desktop's clipboard (a link's address, from the window's menu).
    Q_INVOKABLE void copyText(const QString &text);
    // What was last copied, where copies are kept from the desktop's clipboard (`clipboardKept`); for a check.
    Q_INVOKABLE QString lastCopied() const { return m_copied; }
    // A real key press and release through the window, to whatever has the keyboard; for a check.
    Q_INVOKABLE void hostKey(int key, int modifiers, const QString &text);
    // The same, to another window of the app (the full screen window, a menu's pop-up), which has the keyboard while
    // it is up.
    Q_INVOKABLE void hostKeyTo(QWindow *target, int key, int modifiers, const QString &text);
    // The desktop asks a window to close (the close button, Alt+F4): the window's own `closing` is what answers.
    Q_INVOKABLE void hostCloseTo(QWindow *target);
    // The wheel, in notches (positive is away from you), at a point in the view's pixels.
    Q_INVOKABLE void wheel(int notches, int modifiers, qreal x, qreal y);
    // A block's output as text, and the command it ran as it was typed ("" when the shell did not mark it).
    Q_INVOKABLE QString blockOutput(int id);
    Q_INVOKABLE QString blockCommand(int id);
    // The web address under a point of the view, or "" (see ecto_term::links). The window's menu offers it.
    Q_INVOKABLE QString linkAt(qreal x, qreal y);
    // For checks: the link under the pointer now (shown underlined while Ctrl is held), and where its cells are.
    Q_INVOKABLE QVariantMap linkFacts();
    // A real wheel event through the window, as the desktop would deliver it, at a point in the view's pixels.
    Q_INVOKABLE void hostWheel(int notches, qreal x, qreal y);
    // The same to another window of the app (a menu's pop-up), at a point in that window's pixels.
    Q_INVOKABLE void hostWheelIn(QWindow *target, int notches, qreal x, qreal y);
    // For checks: the place in the scrollback (rows: all of them, those showing, those above) and the scroll bar's
    // thumb as it is drawn, in the view's pixels.
    Q_INVOKABLE QVariantMap scrollFacts();
    Q_INVOKABLE QString selectionText();
    Q_INVOKABLE void copySelection();
    Q_INVOKABLE void resetStats();
    Q_INVOKABLE qreal renderOnce();

    // Room for pictures under a line, without the program knowing. `markLine` holds a place on the lowest row in view
    // whose text has every one of `words` (when `under` is set, a result line starting with it right below takes
    // the mark; with `needResult` a line with no such result line is not marked) and returns the mark, or 0 when no
    // row matches. `setGap` makes `lines` whole terminal lines of room under a mark's row: the rows below it stay
    // where they are, the rows at and above it move up, and what that pushes past the top is clipped. A press in
    // the room belongs to no cell. `dropMark` lets the mark go (and its gap).
    // With `turnStarts`, only the lines below the lowest line that starts a turn count (a line that begins with one of
    // them and is not right under a line that begins with `turnNotUnder`).
    Q_INVOKABLE int markLine(const QStringList &words, const QString &under = QString(), bool needResult = false,
                             const QStringList &turnStarts = QStringList(), const QString &turnNotUnder = QString());
    // A program that draws its lines anew leaves a mark on other words. `settleMark` looks whether `mark` still stands
    // on a line that holds every word of one of `sets` (lists of words); if it does not, and such a line is in view
    // that none of the marks in `taken` stands on, it returns a new mark on the nearest one (the caller drops the old
    // one). Otherwise 0.
    // A line that starts a turn (as for `markLine`) is never taken for the mark's line.
    Q_INVOKABLE int settleMark(int mark, const QVariantList &sets, const QString &under, const QVariantList &taken,
                               const QStringList &turnStarts = QStringList(), const QString &turnNotUnder = QString());
    Q_INVOKABLE void dropMark(int mark);
    Q_INVOKABLE void setGap(int mark, int lines);
    Q_INVOKABLE void clearGap(int mark);
    // Where every row is, for a check: the layout the pointer maps through, and the one the last painted frame used.
    Q_INVOKABLE QVariantMap layoutFacts();

Q_SIGNALS:
    void clipboardChanged();
    void programChanged();
    void fontChanged();
    void colorsChanged();
    void titleChanged();
    void gridChanged();
    void exitedChanged();
    void gapPlacesChanged();
    void tailKindChanged();
    void tailChanged();
    void tailListTopChanged();
    void scrollChanged();
    void blocksChanged();
    void pointerMoved();
    void chosenBlockChanged();
    // The main button was pressed and let go in one place, at this height, where no program asked for the mouse:
    // nothing was selected by it.
    void plainPress(qreal y);
    void takesKeysChanged();
    // The secondary button was pressed at a place in the view, where no program asked for the mouse.
    void menuAsked(qreal x, qreal y);
    // A web address in the terminal was pressed with Ctrl held: the window opens it.
    void linkAsked(const QString &url);
    // The middle button was pressed while the terminal takes no keys: these words are to be pasted where the
    // typing goes.
    void pasteAsked(const QString &words);

protected:
    void componentComplete() override;
    void geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry) override;
    QSGNode *updatePaintNode(QSGNode *oldNode, UpdatePaintNodeData *data) override;
    void keyPressEvent(QKeyEvent *event) override;
    void keyReleaseEvent(QKeyEvent *event) override;
    void mousePressEvent(QMouseEvent *event) override;
    void mouseMoveEvent(QMouseEvent *event) override;
    void mouseReleaseEvent(QMouseEvent *event) override;
    void mouseDoubleClickEvent(QMouseEvent *event) override;
    void wheelEvent(QWheelEvent *event) override;
    void hoverEnterEvent(QHoverEvent *event) override;
    void hoverLeaveEvent(QHoverEvent *event) override;
    void hoverMoveEvent(QHoverEvent *event) override;
    void mouseUngrabEvent() override;
    void focusInEvent(QFocusEvent *event) override;
    void focusOutEvent(QFocusEvent *event) override;

private:
    struct Private;
    std::unique_ptr<Private> d;

    void setupFont();
    void ensureCore();
    void applySize();
    bool reportMouse(int action, int button, Qt::KeyboardModifiers modifiers, const QPointF &at);
    // A selection press, drag or release at a point; keeps the scroll timer of a drag held past an edge.
    void selectAt(int kind, qreal x, qreal y);
    void autoscrollTick();
    // The scroll bar at the view's right edge: its thumb (wider under the pointer), whether a point is on the bar,
    // and a drag that takes the thumb's top to a place.
    // The link under the pointer while Ctrl is held is underlined, and the pointer is a hand over it.
    void lookForLink(const QPointF &at, bool wanted);
    QRectF thumbRect() const;
    bool onBar(const QPointF &at) const;
    void dragBarTo(qreal y);
    // Where the gaps are now, from the core's marks; updates the layout the pointer maps through, and tells QML.
    Q_INVOKABLE void refreshMarks();
    struct CellHit;
    CellHit cellAt(qreal x, qreal y);
    Q_INVOKABLE void applyFrameState(const QString &title, bool titleChanged, int cols, int rows, bool exited);

    QString m_tailKind;
    int m_tailFrom = -1;
    bool m_tailDrawn = false;
    int m_tailUntil = -1;
    QString m_tailText;
    int m_tailListFrom = -1;
    QString m_tailLine;
    bool m_tailLineKnown = false;
    QString m_tailRemote;
    qreal m_tailListTop = -1;
    QStringList m_tailList;
    bool m_takesKeys = true;
    QString m_program;
    QString m_directory;
    QString m_environment;
    QList<QColor> m_namedColors;
    QByteArray namedColorsText() const;
    bool m_shellMarks = true;
    bool m_shortcutProtection = true;
    bool m_clipboardKept = false;
    QString m_copied;
    bool m_shellPrompt = true;
    // The terminal's starting colors; the window's theme sets them before the terminal starts.
    QColor m_foreground = QColor(0xe4, 0xe4, 0xe7);
    QColor m_background = QColor(0x18, 0x18, 0x1b);
    QColor m_blockFailed = QColor(0xf8, 0x71, 0x71, 23);
    QColor m_blockLine = QColor(0x2a, 0x2a, 0x2e);
    QColor m_blockChosen = QColor(0x23, 0x23, 0x27);
    int m_chosenBlock = -1;
    qreal m_scrollFoot = 0;
    // The height the scroll bar runs over: the view's, less the foot it keeps clear of.
    qreal barTrack() const { return qMax<qreal>(0, height() - m_scrollFoot); }
    QColor m_selection = QColor(0x3a, 0x3a, 0x52);
    QString m_fontFile;
    QString m_fontFamily = QStringLiteral("monospace");
    int m_fontPixelSize = 14;
    int m_lineHeight = 22;
    int m_padding = 12;  // left and right of the text
    int m_paddingY = 12; // above and below it
    QString m_renderType = QStringLiteral("native");
    QString m_title;
    int m_cols = 0;
    int m_rows = 0;
    bool m_exited = false;
};
