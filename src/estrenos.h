// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS Estrenos, the viewer's side: an add-on that sells its films shows a
// box office on their pages. A ticket is bought in the browser, on the
// add-on's own checkout (its payment platform sells it; ARIS sees neither
// the card nor the sale); the code it gives is kept by the system's
// credential store, and played with. How far a film is watched goes to that
// add-on alone, unless the viewer turns it off.
#pragma once

#include <QJsonObject>
#include <QObject>
#include <QTimer>
#include <QUrl>
#include <QVariantMap>

class Addons;
class MpvPlayer;
class InterfaceLanguage;

class Estrenos : public QObject
{
    Q_OBJECT
    // the checkout under way: {state ("opening" | "waiting" | "paid" |
    //  "thanks" | "failed" | "refused" | "error"), addonUrl, film, title,
    //  offer, test, error, validFrom, validUntil, hours}, {} none
    Q_PROPERTY(QVariantMap checkout READ checkout NOTIFY checkoutChanged FINAL)
    // what is bought here: [{addonUrl, addonId, film, title, offer, validFrom,
    //  validUntil, hours, started, label}]
    Q_PROPERTY(QVariantList purchases READ purchases NOTIFY purchasesChanged FINAL)
    // goes up whenever what is bought (or the time) changes: for bindings
    Q_PROPERTY(int revision READ revision NOTIFY purchasesChanged FINAL)
    // how far one watches goes to the film's add-on (anonymously)
    Q_PROPERTY(bool sharesViewing READ sharesViewing WRITE setSharesViewing NOTIFY sharesViewingChanged FINAL)
    // a link that adds an add-on, to confirm first: {kind: "redeem", host, addonUrl}, {} none
    Q_PROPERTY(QVariantMap pendingLink READ pendingLink NOTIFY pendingLinkChanged FINAL)

public:
    Estrenos(Addons *addons, MpvPlayer *player, InterfaceLanguage *language, QObject *parent = nullptr);

    QVariantMap checkout() const { return m_checkout; }
    QVariantList purchases() const;
    int revision() const { return m_revision; }
    bool sharesViewing() const { return m_sharesViewing; }
    void setSharesViewing(bool on);
    QVariantMap pendingLink() const { return m_pendingLink; }

    // what one has of a film: {owned, offer, state ("ready" | "not_yet" |
    //  "expired"), validFrom, validUntil, hours, started, label}
    Q_INVOKABLE QVariantMap ownership(const QString &addonUrl, const QString &film) const;
    // a price in the interface's language: (600, "EUR") → "6,00 €"; short:
    // whole amounts without cents ("5 €", a tip)
    Q_INVOKABLE QString money(int cents, const QString &currency, bool brief = false) const;

    // the add-on's checkout in the browser, then its code once paid (item:
    // the film as for play(), to play it right after)
    Q_INVOKABLE void buy(const QString &addonUrl, const QString &film, const QString &offer, int tip, const QVariantMap &item);
    // the notes to type a code in, or to find purchases again (a page asks;
    // the window shows them)
    Q_INVOKABLE void askCode(const QString &addonUrl) { emit codeAsked(addonUrl); }
    Q_INVOKABLE void askRecover(const QString &addonUrl) { emit recoverAsked(addonUrl); }
    Q_INVOKABLE void reopenCheckout();
    Q_INVOKABLE void cancelCheckout();
    // a code typed in (bought on another device, a screener)
    Q_INVOKABLE void redeem(const QString &addonUrl, const QString &code);
    // a buyer's codes again (a new computer): the email and the order number
    Q_INVOKABLE void recover(const QString &addonUrl, const QString &email, const QString &order);
    // plays a film with its code (or a free one); item as for Addons::play
    Q_INVOKABLE void play(const QString &addonUrl, const QString &film, const QVariantMap &item);
    // the code itself (to take it to another device)
    Q_INVOKABLE QString codeOf(const QString &addonUrl, const QString &film) const;
    // a confirmed link: done; a declined one: forgotten
    Q_INVOKABLE void acceptLink();
    Q_INVOKABLE void declineLink();

    // aris://estrenos/return?addon=<id>&session=<s>,
    // aris://estrenos/redeem?addon=<manifest>&code=<code>
    bool handleLink(const QUrl &url);

signals:
    void checkoutChanged();
    void purchasesChanged();
    void sharesViewingChanged();
    void pendingLinkChanged();
    // redeem(): what came of it
    void redeemed(bool ok, const QString &message, const QString &addonUrl, const QString &film);
    void recovered(int count, const QString &error);
    // play(): looking for it, or why it does not play
    void opening(const QString &title);
    void playFailed(const QString &message);
    // a link to bring ARIS to the front (a checkout coming back)
    void raise();
    void codeAsked(const QString &addonUrl);
    void recoverAsked(const QString &addonUrl);

private:
    struct Purchase
    {
        QString addonId, film, title, offer, ref, label;
        double validFrom = 0, validUntil = 0;
        int hours = 0;
        bool started = false;
    };
    QString addonIdOf(const QString &addonUrl) const;
    QString baseOf(const QString &addonUrl) const;
    QString viewerFor(const QString &addonId);
    void post(const QString &addonUrl, const QString &path, const QJsonObject &body,
              const std::function<void(int status, const QJsonObject &answer, const QString &error)> &done);
    // a code's answer kept: its secret in the store, the rest in the file
    void keep(const QString &addonId, const QJsonObject &info);
    const Purchase *bestFor(const QString &addonId, const QString &film) const;
    void claim();
    void setCheckout(const QVariantMap &c);
    void load();
    void save() const;
    void bump();
    // how far it was watched, to the add-on now and then
    void sendViewing(bool finished);
    QString errorText(const QString &error, const QJsonObject &answer) const;

    Addons *m_addons;
    MpvPlayer *m_player;
    InterfaceLanguage *m_language;
    QList<Purchase> m_purchases;
    QHash<QString, QString> m_viewers; // add-on id → its viewer id
    QVariantMap m_checkout;
    QTimer m_poll;
    qint64 m_pollUntil = 0;
    QTimer m_tick;
    int m_revision = 0;
    bool m_sharesViewing = true;
    QVariantMap m_pendingLink;
    // the film playing from a box office
    QString m_playingAddon, m_playingFilm, m_playingVideoUrl;
    QTimer m_viewingTimer;
    int m_lastMinute = -1;
};
