// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS - game controllers (Xbox, PlayStation, Switch Pro, 8BitDo…) through
// SDL3, as actions: "up", "down", "left", "right", "accept", "back", "play",
// "options", "sections", "menu", "prev", "next", "pageUp", "pageDown",
// "search" (L3), "extra" (R3), "volumeUp", "volumeDown". In TV mode the keyboard (and a remote,
// which is one) gives the same actions. Exposed to QML as `Gamepad`.
#pragma once

#include <QHash>
#include <QObject>
#include <QStringList>
#include <QThread>
#include <QTimer>

// SDL, on a thread of its own: its devices are looked at and read there, so
// a controller (or a driver: some keyboards' and mice's software shows up as
// one) that keeps SDL waiting never keeps the interface waiting
class PadReader : public QObject
{
    Q_OBJECT
public:
    enum Kind { Started, Failed, Added, Removed, Button, Axis, Seen };
    Q_ENUM(Kind)
    void start();
    void rumble(quint32 id, int ms);
    void stop();
signals:
    // (id: the controller; code: its button or axis; value: down (1/0) or the axis, -1..1)
    void event(int kind, quint32 id, int code, float value, const QString &name, const QString &family, const QString &model);
private:
    void pump();
    QTimer *m_pump = nullptr;
    QHash<quint32, void *> m_pads; // SDL_JoystickID → SDL_Gamepad*
    bool m_up = false;
};

class Gamepad : public QObject
{
    Q_OBJECT
    // a controller is connected (the last one connected is the one named)
    Q_PROPERTY(bool connected READ connected NOTIFY connectedChanged FINAL)
    Q_PROPERTY(QString name READ name NOTIFY connectedChanged FINAL)
    // its family, for the buttons' names: "xbox", "playstation", "nintendo", "generic"
    Q_PROPERTY(QString family READ family NOTIFY connectedChanged FINAL)
    // its model's id (the same for every controller of that model)
    Q_PROPERTY(QString model READ model NOTIFY connectedChanged FINAL)
    // TV mode is on: the keyboard gives actions too, and the pointer hides
    Q_PROPERTY(bool tvMode READ tvMode WRITE setTvMode NOTIFY tvModeChanged FINAL)
    // something to type into is shown (TV search): letters come as "char", Backspace as "erase"
    Q_PROPERTY(bool typing READ typing WRITE setTyping NOTIFY typingChanged FINAL)
    // SDL could not start (no controllers then)
    Q_PROPERTY(bool available READ available NOTIFY availableChanged FINAL)
    // B is being held (in TV mode, held long it gives "leaveTv")
    // TV mode, and the mouse is what moved last (its hover may choose)
    Q_PROPERTY(bool pointer READ pointer NOTIFY pointerChanged FINAL)
    Q_PROPERTY(bool holdingBack READ holdingBack NOTIFY holdingBackChanged FINAL)
    // how long B has to be held, in ms (counted from when it went down)
    Q_PROPERTY(int holdBackTime READ holdBackTime CONSTANT FINAL)

public:
    explicit Gamepad(QObject *parent = nullptr);
    ~Gamepad() override;

    bool connected() const { return !m_pads.isEmpty(); }
    QString name() const { return m_name; }
    QString family() const { return m_family; }
    QString model() const { return m_model; }
    bool tvMode() const { return m_tvMode; }
    void setTvMode(bool on);
    bool typing() const { return m_typing; }
    void setTyping(bool on);
    bool available() const { return m_available; }
    bool holdingBack() const { return m_holdingBack; }
    bool pointer() const { return m_tvMode && !m_pointerHidden; }
    int holdBackTime() const { return 3000; }

    // (for testing: actions given by name, one after another, "right,right,accept")
    Q_INVOKABLE void inject(const QString &actions, int interval = 350);
    // a short rumble (when the controller has one)
    Q_INVOKABLE void rumble(int ms = 60);
    // an action from the screen itself (a hint clicked): as the controller's,
    // and the pointer stays
    Q_INVOKABLE void trigger(const QString &action);

signals:
    void availableChanged();
    void connectedChanged();
    // a controller was just plugged in or paired (not the ones there at start)
    void arrived(const QString &name, const QString &model);
    void action(const QString &name, const QString &text);
    void tvModeChanged();
    void typingChanged();
    void holdingBackChanged();
    void pointerChanged();

protected:
    bool eventFilter(QObject *watched, QEvent *event) override;

private:
    void onPad(int kind, quint32 id, int code, float value, const QString &name, const QString &family, const QString &model);
    void press(const QString &action, bool repeats);
    void release(const QString &action);
    void emitAction(const QString &action, const QString &text = QString());
    void updateNames();
    void updatePointer();

    bool m_available = false;
    bool m_started = false;
    QThread m_padThread;
    PadReader *m_reader = nullptr;
    // the controllers connected: their names, family and model
    struct Pad { QString name, family, model; };
    QHash<quint32, Pad> m_pads;
    quint32 m_last = 0;
    QString m_name, m_family, m_model;
    bool m_tvMode = false;
    bool m_typing = false;
    bool m_pointerHidden = false;
    int m_wheelX = 0, m_wheelY = 0;

    // held actions repeat (the directions, volume, the triggers)
    struct Held { QTimer *timer = nullptr; int count = 0; };
    QHash<QString, Held> m_held;
    // the sticks and triggers as directions: which one each is holding now
    QHash<int, QString> m_axisAction;
    // B held: shown after a moment, "leaveTv" after holdBackTime
    QTimer m_holdShow, m_holdDone;
    bool m_holdingBack = false;
    void setHoldingBack(bool on);
    QStringList m_injected;
    QTimer m_inject;
};
