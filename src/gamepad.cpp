// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "gamepad.h"

#include <QCursor>
#include <QGuiApplication>
#include <QKeyEvent>
#include <QMouseEvent>
#include <QWheelEvent>
#include <cstdlib>
#include <QLoggingCategory>
#include <QWindow>

#ifdef HAVE_SDL
#include <SDL3/SDL.h>
#endif

Q_LOGGING_CATEGORY(lcPad, "aris.gamepad")

#ifdef HAVE_SDL
namespace {
// held: how long before it repeats, then how often (faster after a while)
constexpr int kFirstRepeat = 400;
constexpr int kRepeat = 90;
constexpr int kFastRepeat = 50;
// a stick counts as pushed past this, and as let go under the second
constexpr float kPush = 0.5f;
constexpr float kLetGo = 0.35f;

bool repeating(const QString &a)
{
    return a == u"up" || a == u"down" || a == u"left" || a == u"right" || a == u"volumeUp" || a == u"volumeDown"
           || a == u"pageUp" || a == u"pageDown";
}

QString familyOf(SDL_GamepadType type)
{
    switch (type) {
    case SDL_GAMEPAD_TYPE_XBOX360:
    case SDL_GAMEPAD_TYPE_XBOXONE:
        return QStringLiteral("xbox");
    case SDL_GAMEPAD_TYPE_PS3:
    case SDL_GAMEPAD_TYPE_PS4:
    case SDL_GAMEPAD_TYPE_PS5:
        return QStringLiteral("playstation");
    case SDL_GAMEPAD_TYPE_NINTENDO_SWITCH_PRO:
    case SDL_GAMEPAD_TYPE_NINTENDO_SWITCH_JOYCON_LEFT:
    case SDL_GAMEPAD_TYPE_NINTENDO_SWITCH_JOYCON_RIGHT:
    case SDL_GAMEPAD_TYPE_NINTENDO_SWITCH_JOYCON_PAIR:
        return QStringLiteral("nintendo");
    default:
        return QStringLiteral("generic");
    }
}
} // namespace
#else
namespace {
constexpr int kFirstRepeat = 400;
constexpr int kRepeat = 90;
constexpr int kFastRepeat = 50;
}
#endif

Gamepad::Gamepad(QObject *parent)
    : QObject(parent)
{
    // (no window of SDL's own: its events come whatever window is active,
    // and a thread of its own watches the devices)
#ifdef HAVE_SDL
    // (SDL on its own thread: started a little after the interface, so the
    // controllers already there are told once it is up to ask about them)
    m_available = true;
    m_reader = new PadReader;
    m_reader->moveToThread(&m_padThread);
    m_padThread.setObjectName(QStringLiteral("controllers"));
    connect(&m_padThread, &QThread::finished, m_reader, &QObject::deleteLater);
    connect(m_reader, &PadReader::event, this, &Gamepad::onPad, Qt::QueuedConnection);
    m_padThread.start(QThread::LowPriority);
    QTimer::singleShot(1500, m_reader, &PadReader::start);
#endif
    m_inject.setSingleShot(false);
    connect(&m_inject, &QTimer::timeout, this, [this] {
        if (m_injected.isEmpty()) {
            m_inject.stop();
            return;
        }
        emitAction(m_injected.takeFirst());
    });
    qApp->installEventFilter(this);
    m_holdShow.setSingleShot(true);
    m_holdShow.setInterval(250);
    connect(&m_holdShow, &QTimer::timeout, this, [this] { if (m_tvMode) setHoldingBack(true); });
    m_holdDone.setSingleShot(true);
    // (the screen's pill leaves TV mode as it fills up; this is only in case
    // nothing draws it)
    m_holdDone.setInterval(holdBackTime() + 600);
    connect(&m_holdDone, &QTimer::timeout, this, [this] {
        setHoldingBack(false);
        if (m_tvMode)
            emitAction(QStringLiteral("leaveTv"));
    });
}

void Gamepad::trigger(const QString &action)
{
    emit this->action(action, QString());
}

void Gamepad::setHoldingBack(bool on)
{
    if (m_holdingBack == on)
        return;
    m_holdingBack = on;
    emit holdingBackChanged();
}

Gamepad::~Gamepad()
{
#ifdef HAVE_SDL
    // (its controllers closed and SDL left on its thread; a moment at most)
    if (m_reader)
        QMetaObject::invokeMethod(m_reader, &PadReader::stop, Qt::QueuedConnection);
    m_padThread.quit();
    m_padThread.wait(800);
#endif
}

void Gamepad::setTvMode(bool on)
{
    if (m_tvMode == on)
        return;
    m_tvMode = on;
    emit pointerChanged();
    if (!on) {
        setTyping(false);
        m_holdShow.stop();
        m_holdDone.stop();
        setHoldingBack(false);
    }
    updatePointer();
    emit tvModeChanged();
}

void Gamepad::setTyping(bool on)
{
    if (m_typing == on)
        return;
    m_typing = on;
    emit typingChanged();
}

void Gamepad::inject(const QString &actions, int interval)
{
    m_injected = actions.split(QLatin1Char(','), Qt::SkipEmptyParts);
    for (QString &a : m_injected)
        a = a.trimmed();
    m_inject.setInterval(interval);
    m_inject.start();
}

void Gamepad::rumble(int ms)
{
#ifndef HAVE_SDL
    Q_UNUSED(ms);
#else
    if (m_reader && m_pads.contains(m_last)) {
        const quint32 id = m_last;
        QMetaObject::invokeMethod(m_reader, [r = m_reader, id, ms] { r->rumble(id, ms); }, Qt::QueuedConnection);
    }
#endif
}

void Gamepad::updateNames()
{
    if (!m_pads.contains(m_last) && !m_pads.isEmpty())
        m_last = m_pads.constBegin().key();
    const Pad p = m_pads.value(m_last);
    m_name = p.name;
    m_family = p.family;
    m_model = p.model;
}

// ---- SDL, on its own thread -------------------------------------------------

void PadReader::start()
{
#ifdef HAVE_SDL
    SDL_SetHint(SDL_HINT_JOYSTICK_ALLOW_BACKGROUND_EVENTS, "1");
    SDL_SetHint(SDL_HINT_JOYSTICK_THREAD, "1");
    m_up = SDL_Init(SDL_INIT_GAMEPAD);
    if (!m_up) {
        qCWarning(lcPad) << "controllers unavailable:" << SDL_GetError();
        emit event(Failed, 0, 0, 0, {}, {}, {});
        return;
    }
    m_pump = new QTimer(this);
    m_pump->setInterval(250);
    connect(m_pump, &QTimer::timeout, this, &PadReader::pump);
    m_pump->start();
    pump();
#endif
}

void PadReader::stop()
{
#ifdef HAVE_SDL
    if (m_pump)
        m_pump->stop();
    for (auto *p : std::as_const(m_pads))
        SDL_CloseGamepad(static_cast<SDL_Gamepad *>(p));
    m_pads.clear();
    if (m_up)
        SDL_Quit();
    m_up = false;
#endif
}

void PadReader::rumble(quint32 id, int ms)
{
#ifdef HAVE_SDL
    if (auto *p = static_cast<SDL_Gamepad *>(m_pads.value(id)))
        SDL_RumbleGamepad(p, 0x2800, 0x5000, quint32(ms));
#else
    Q_UNUSED(id);
    Q_UNUSED(ms);
#endif
}

void PadReader::pump()
{
#ifdef HAVE_SDL
    SDL_Event e;
    while (SDL_PollEvent(&e)) {
        switch (e.type) {
        case SDL_EVENT_JOYSTICK_ADDED:
            // (what the system shows, for the diagnostics: a controller SDL
            // does not know as a gamepad is not used)
            qCInfo(lcPad) << "device:" << SDL_GetJoystickNameForID(e.jdevice.which)
                          << "gamepad:" << SDL_IsGamepad(e.jdevice.which);
            break;
        case SDL_EVENT_GAMEPAD_ADDED: {
            const SDL_JoystickID id = e.gdevice.which;
            if (m_pads.contains(id))
                break;
            SDL_Gamepad *p = SDL_OpenGamepad(id);
            if (!p) {
                qCWarning(lcPad) << "cannot open the controller:" << SDL_GetError();
                break;
            }
            m_pads.insert(id, p);
            char guid[64] = {};
            SDL_GUIDToString(SDL_GetGamepadGUIDForID(id), guid, sizeof(guid));
            m_pump->setInterval(16);
            emit event(Added, id, 0, 0, QString::fromUtf8(SDL_GetGamepadName(p)), familyOf(SDL_GetGamepadType(p)),
                       QString::fromLatin1(guid));
            break;
        }
        case SDL_EVENT_GAMEPAD_REMOVED: {
            const SDL_JoystickID id = e.gdevice.which;
            if (auto *p = static_cast<SDL_Gamepad *>(m_pads.take(id)))
                SDL_CloseGamepad(p);
            if (m_pads.isEmpty())
                m_pump->setInterval(250);
            emit event(Removed, id, 0, 0, {}, {}, {});
            break;
        }
        case SDL_EVENT_GAMEPAD_BUTTON_DOWN:
        case SDL_EVENT_GAMEPAD_BUTTON_UP:
            emit event(Button, e.gbutton.which, e.gbutton.button, e.type == SDL_EVENT_GAMEPAD_BUTTON_DOWN ? 1 : 0, {}, {}, {});
            break;
        case SDL_EVENT_GAMEPAD_AXIS_MOTION:
            emit event(Axis, e.gaxis.which, e.gaxis.axis, e.gaxis.value / 32767.0f, {}, {}, {});
            break;
        default:
            break;
        }
    }
#endif
}

// ---- what the controllers do, here ------------------------------------------

void Gamepad::onPad(int kind, quint32 id, int code, float value, const QString &name, const QString &family, const QString &model)
{
#ifndef HAVE_SDL
    Q_UNUSED(kind); Q_UNUSED(id); Q_UNUSED(code); Q_UNUSED(value); Q_UNUSED(name); Q_UNUSED(family); Q_UNUSED(model);
#else
    const bool active = QGuiApplication::applicationState() == Qt::ApplicationActive;
    switch (kind) {
    case PadReader::Failed:
        m_available = false;
        emit availableChanged();
        return;
    case PadReader::Added:
        m_pads.insert(id, Pad{name, family, model});
        m_last = id;
        updateNames();
        qCInfo(lcPad) << "connected:" << m_name << m_family;
        emit connectedChanged();
        emit arrived(m_name, m_model);
        return;
    case PadReader::Removed:
        m_pads.remove(id);
        if (m_last == id)
            m_last = 0;
        updateNames();
        if (m_pads.isEmpty()) {
            for (const QString &a : m_held.keys())
                release(a);
            m_axisAction.clear();
        }
        emit connectedChanged();
        return;
    default:
        break;
    }
    {
        switch (kind) {
        case PadReader::Button: {
            const bool down = value > 0.5f;
            if (down && m_last != id && m_pads.contains(id)) {
                m_last = id;
                updateNames();
                emit connectedChanged();
            }
            // (Nintendo's A is on the right, and accepts there)
            const bool nintendo = m_family == u"nintendo";
            QString a;
            switch (code) {
            case SDL_GAMEPAD_BUTTON_SOUTH: a = nintendo ? QStringLiteral("back") : QStringLiteral("accept"); break;
            case SDL_GAMEPAD_BUTTON_EAST: a = nintendo ? QStringLiteral("accept") : QStringLiteral("back"); break;
            case SDL_GAMEPAD_BUTTON_WEST: a = QStringLiteral("play"); break;
            case SDL_GAMEPAD_BUTTON_NORTH: a = QStringLiteral("options"); break;
            case SDL_GAMEPAD_BUTTON_BACK: a = QStringLiteral("sections"); break;
            case SDL_GAMEPAD_BUTTON_START: a = QStringLiteral("menu"); break;
            case SDL_GAMEPAD_BUTTON_LEFT_SHOULDER: a = QStringLiteral("prev"); break;
            case SDL_GAMEPAD_BUTTON_RIGHT_SHOULDER: a = QStringLiteral("next"); break;
            case SDL_GAMEPAD_BUTTON_LEFT_STICK: a = QStringLiteral("search"); break;
            case SDL_GAMEPAD_BUTTON_RIGHT_STICK: a = QStringLiteral("extra"); break;
            case SDL_GAMEPAD_BUTTON_DPAD_UP: a = QStringLiteral("up"); break;
            case SDL_GAMEPAD_BUTTON_DPAD_DOWN: a = QStringLiteral("down"); break;
            case SDL_GAMEPAD_BUTTON_DPAD_LEFT: a = QStringLiteral("left"); break;
            case SDL_GAMEPAD_BUTTON_DPAD_RIGHT: a = QStringLiteral("right"); break;
            default: break; // (the Guide button is the system's and Steam's)
            }
            if (a.isEmpty())
                break;
            // (B held long: back to the desktop)
            if (a == u"back") {
                if (down && active && m_tvMode) {
                    m_holdShow.start();
                    m_holdDone.start();
                } else if (!down) {
                    m_holdShow.stop();
                    m_holdDone.stop();
                    setHoldingBack(false);
                }
            }
            if (down && active)
                press(a, repeating(a));
            else if (!down)
                release(a);
            break;
        }
        case PadReader::Axis: {
            const int axis = code;
            const float v = value;
            QString want;
            const QString now = m_axisAction.value(axis);
            const float held = now.isEmpty() ? kPush : kLetGo;
            switch (axis) {
            case SDL_GAMEPAD_AXIS_LEFTX:
                want = v <= -held ? QStringLiteral("left") : v >= held ? QStringLiteral("right") : QString();
                break;
            case SDL_GAMEPAD_AXIS_LEFTY:
                want = v <= -held ? QStringLiteral("up") : v >= held ? QStringLiteral("down") : QString();
                break;
            case SDL_GAMEPAD_AXIS_RIGHTY:
                want = v <= -held ? QStringLiteral("volumeUp") : v >= held ? QStringLiteral("volumeDown") : QString();
                break;
            case SDL_GAMEPAD_AXIS_LEFT_TRIGGER:
                want = v >= held ? QStringLiteral("pageUp") : QString();
                break;
            case SDL_GAMEPAD_AXIS_RIGHT_TRIGGER:
                want = v >= held ? QStringLiteral("pageDown") : QString();
                break;
            default:
                break;
            }
            if (want == now)
                break;
            if (!now.isEmpty())
                release(now);
            if (want.isEmpty()) {
                m_axisAction.remove(axis);
            } else {
                m_axisAction.insert(axis, want);
                if (active)
                    press(want, true);
            }
            break;
        }
        default:
            break;
        }
    }
#endif
}

void Gamepad::press(const QString &action, bool repeats)
{
    emitAction(action);
    if (!repeats)
        return;
    Held &h = m_held[action];
    if (!h.timer) {
        h.timer = new QTimer(this);
        connect(h.timer, &QTimer::timeout, this, [this, action] {
            Held &held = m_held[action];
            if (QGuiApplication::applicationState() != Qt::ApplicationActive) {
                release(action);
                return;
            }
            ++held.count;
            held.timer->setInterval(held.count > 10 ? kFastRepeat : kRepeat);
            emitAction(action);
        });
    }
    h.count = 0;
    h.timer->setInterval(kFirstRepeat);
    h.timer->start();
}

void Gamepad::release(const QString &action)
{
    auto it = m_held.find(action);
    if (it == m_held.end())
        return;
    if (it->timer)
        it->timer->stop();
}

void Gamepad::emitAction(const QString &which, const QString &text)
{
    if (m_tvMode && !m_pointerHidden) {
        m_pointerHidden = true;
        updatePointer();
        emit pointerChanged();
    }
    emit action(which, text);
}

void Gamepad::updatePointer()
{
    // (TV mode: the pointer goes with the first action, and comes back with the mouse)
    const bool hide = m_tvMode && m_pointerHidden;
    static bool overridden = false;
    if (hide && !overridden) {
        QGuiApplication::setOverrideCursor(QCursor(Qt::BlankCursor));
        overridden = true;
    } else if (!hide && overridden) {
        QGuiApplication::restoreOverrideCursor();
        overridden = false;
    }
}

bool Gamepad::eventFilter(QObject *watched, QEvent *event)
{
    if (!m_tvMode)
        return QObject::eventFilter(watched, event);
    const QEvent::Type t = event->type();
    if (t == QEvent::MouseMove && m_pointerHidden) {
        m_pointerHidden = false;
        updatePointer();
        emit pointerChanged();
        return QObject::eventFilter(watched, event);
    }
    // the mouse in TV mode: the wheel goes up and down (with Shift, or a
    // sideways wheel, along); the right button is Options, the side one Back
    if (qobject_cast<QWindow *>(watched)) {
        if (t == QEvent::Wheel) {
            auto *w = static_cast<QWheelEvent *>(event);
            QPoint d = w->angleDelta();
            if (w->modifiers() & Qt::ShiftModifier && d.x() == 0)
                d = QPoint(d.y(), 0);
            m_wheelX += d.x();
            m_wheelY += d.y();
            while (std::abs(m_wheelY) >= 120) {
                const bool up = m_wheelY > 0;
                m_wheelY += up ? -120 : 120;
                trigger(up ? QStringLiteral("up") : QStringLiteral("down"));
            }
            while (std::abs(m_wheelX) >= 120) {
                const bool left = m_wheelX > 0;
                m_wheelX += left ? -120 : 120;
                trigger(left ? QStringLiteral("left") : QStringLiteral("right"));
            }
            return true;
        }
        if (t == QEvent::MouseButtonPress) {
            const auto b = static_cast<QMouseEvent *>(event)->button();
            if (b == Qt::RightButton) { trigger(QStringLiteral("options")); return true; }
            if (b == Qt::BackButton) { trigger(QStringLiteral("back")); return true; }
            if (b == Qt::ForwardButton) return true;
        }
        if (t == QEvent::MouseButtonRelease) {
            const auto b = static_cast<QMouseEvent *>(event)->button();
            if (b == Qt::RightButton || b == Qt::BackButton || b == Qt::ForwardButton)
                return true;
        }
    }
    if (t != QEvent::KeyPress && t != QEvent::ShortcutOverride)
        return QObject::eventFilter(watched, event);
    // (only once, at the window: the event goes on to the item with the focus)
    if (!qobject_cast<QWindow *>(watched))
        return QObject::eventFilter(watched, event);
    auto *k = static_cast<QKeyEvent *>(event);
    const auto mods = k->modifiers() & ~(Qt::KeypadModifier | Qt::ShiftModifier);
    if (mods != Qt::NoModifier)
        return QObject::eventFilter(watched, event);
    QString a, text;
    switch (k->key()) {
    case Qt::Key_Up: a = QStringLiteral("up"); break;
    case Qt::Key_Down: a = QStringLiteral("down"); break;
    case Qt::Key_Left: a = QStringLiteral("left"); break;
    case Qt::Key_Right: a = QStringLiteral("right"); break;
    case Qt::Key_Return:
    case Qt::Key_Enter:
    case Qt::Key_Select: a = QStringLiteral("accept"); break;
    case Qt::Key_Escape:
    case Qt::Key_Back: a = QStringLiteral("back"); break;
    case Qt::Key_Backspace: a = m_typing ? QStringLiteral("erase") : QStringLiteral("back"); break;
    case Qt::Key_Space:
        if (m_typing) { a = QStringLiteral("char"); text = QStringLiteral(" "); }
        else a = QStringLiteral("play");
        break;
    case Qt::Key_MediaPlay:
    case Qt::Key_MediaPause:
    case Qt::Key_MediaTogglePlayPause: a = QStringLiteral("play"); break;
    case Qt::Key_MediaPrevious: a = QStringLiteral("prev"); break;
    case Qt::Key_MediaNext: a = QStringLiteral("next"); break;
    case Qt::Key_Menu: a = QStringLiteral("options"); break;
    case Qt::Key_Tab: a = QStringLiteral("sections"); break;
    case Qt::Key_F1: a = QStringLiteral("menu"); break;
    case Qt::Key_PageUp: a = QStringLiteral("pageUp"); break;
    case Qt::Key_PageDown: a = QStringLiteral("pageDown"); break;
    case Qt::Key_Home: a = QStringLiteral("prev"); break;
    case Qt::Key_End: a = QStringLiteral("next"); break;
    default:
        if (m_typing && !k->text().isEmpty() && k->text().at(0).isPrint()) {
            a = QStringLiteral("char");
            text = k->text();
        } else if (!m_typing && k->key() == Qt::Key_Slash) {
            a = QStringLiteral("search");
        } else if (!m_typing && k->key() == Qt::Key_S) {
            // (R3's: in the player, the subtitles)
            a = QStringLiteral("extra");
        } else if (!m_typing && k->key() == Qt::Key_O) {
            // (a keyboard seldom has the Menu key: O for Options)
            a = QStringLiteral("options");
        }
        break;
    }
    if (a.isEmpty())
        return QObject::eventFilter(watched, event);
    if (t == QEvent::ShortcutOverride) {
        // (ours: no shortcut of the app takes it)
        event->accept();
        return true;
    }
    emitAction(a, text);
    return true;
}
